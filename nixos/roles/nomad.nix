{
  catalog,
  config,
  pkgs,
  lib,
  self,
  ...
}:
with lib;
let
  cfg = config.roles.nomad;
  datacenter = "skynet";
in
{
  options.roles.nomad = with types; {
    enableServer = mkEnableOption "Enable Nomad Server (Coordinator)";
    enableClient = mkEnableOption "Enable Nomad Client (Worker)";

    retryJoin = mkOption {
      type = listOf str;
      description = "List of server host or IPs to join to datacenter";
      # Use catalog nomad servers by default.
      default = catalog.nomad.servers;
    };

    dataDir = mkOption {
      type = path;
      description = "Where nomad stores its state";
      default = "/var/lib/nomad";
    };

    client = mkOption {
      type = submodule {
        options = {
          allocDir = mkOption {
            type = nullOr path;
            description = "Where nomad client stores alloc data";
            default = null;
          };

          hostVolumes = mkOption {
            type = attrsOf (submodule {
              options = {
                path = mkOption {
                  type = path;
                  description = "Path on host filesystem";
                };

                readOnly = mkOption {
                  type = bool;
                  description = "Prevents writes to volume";
                  default = true;
                };
              };
            });
            description = "Host volumes";
            # Allow docker socket by default.
            default = {
              "docker-sock-ro" = {
                path = "/var/run/docker.sock";
                readOnly = true;
              };
            };
          };

          meta = mkOption {
            type = attrs;
            description = "Nomad metadata entries";
            # Use node catalog meta tags if defined.
            default = lib.mkIf (self ? nomad.meta) self.nomad.meta;
          };

          volumesDir = mkOption {
            type = nullOr path;
            default = null;
            description = "Where nomad places plugin controlled host volumes. Must be an absolute path.";
          };
        };
      };
      description = "Client (worker) Nomad configuration";
      default = { };
    };
  };

  config = mkMerge [
    # Configure if either client or server is enabled.
    (mkIf (cfg.enableServer || cfg.enableClient) {
      age.secrets = {
        nomad-consul-token.file = ../secrets/nomad-consul-token.age;
        nomad-encrypt.file = ../secrets/nomad-encrypt.age;
        nomad-server-client-key.file = ../secrets/nomad-server-client-key.age;
      };

      # Create envfiles containing encryption keys.
      age-template.files = {
        "nomad-secrets.hcl" = {
          vars = {
            consulToken = config.age.secrets.nomad-consul-token.path;
            encrypt = config.age.secrets.nomad-encrypt.path;
          };
          content = ''
            consul {
              token = "$consulToken"
            }
            server {
              encrypt = "$encrypt"
            }
          '';
        };
      };

      systemd.services.nomad = {
        after = [ "consul.service" ];
        wants = [ "consul.service" ];

        # Client fingerprinting needs a default route and the server peers
        # dial our advertised mesh address, so a too-early start is fatal.
        # The module orders us after network-online.target; if that is ever
        # reached before the network is really there, keep retrying instead
        # of dying at the start limit (nc-um350-2, 2026-11-28; see
        # roles/consul.nix). The upstream module pins this to 10.
        unitConfig.StartLimitIntervalSec = mkForce 0;
      };

      users.users.nomad = {
        description = "Nomad volume user";
        isSystemUser = true;
        uid = 3003;
        group = "nomad";
      };

      users.groups.nomad = {
        gid = 3003;
      };

      # Nomad shared client & server config.
      services.nomad = {
        enable = true;
        package = pkgs.nomad_1_11;

        dropPrivileges = false;

        settings = {
          datacenter = datacenter;
          data_dir = cfg.dataDir;
          bind_addr = "0.0.0.0";

          # Advertise mesh IPs on members (wireguard-mesh-plan phase 2):
          # the control plane rides wg0. Agents still bind 0.0.0.0; the LAN
          # rules below (phase 5) allow only the servers' break-glass 4646.
          advertise = mkIf (self ? ip.wg) {
            http = self.ip.wg;
            rpc = self.ip.wg;
            serf = self.ip.wg;
          };

          acl.enabled = true;

          # Serve /v1/metrics?format=prometheus from every agent, including
          # server-only hosts; scraped by Prometheus on the metrics host.
          telemetry.prometheus_metrics = true;

          tls = {
            http = true;
            rpc = true;

            ca_file = "${./files/nomad/nomad-ca.pem}";
            cert_file = "${./files/nomad/server-client.pem}";
            key_file = config.age.secrets.nomad-server-client-key.path;

            verify_server_hostname = true;

            # Allow CLI, loadbalancers, browsers without client certs.
            verify_https_client = false;
          };

        };

        extraPackages =
          let
            arch = {
              any = [
                pkgs.cni-plugins
                pkgs.consul
              ];
              x86_64-linux = [
                pkgs.qemu_kvm
                pkgs.getent
              ];
              aarch64-linux = [ ];
            };
          in
          lib.lists.flatten [
            arch.${pkgs.stdenv.hostPlatform.system}
            arch.any
          ];

        # Install extra HCL file to hold secrets.
        # TODO replace with services.nomad.credentials if possible.
        extraSettingsPaths = [ config.age-template.files."nomad-secrets.hcl".path ];
      };
    })

    (mkIf cfg.enableServer {
      # Nomad server config.
      services.nomad = {
        settings = {
          server = {
            enabled = true;
            bootstrap_expect = 3;

            # Explicit peer discovery (consul-removal-plan phase 0): servers
            # find each other via mesh IPs instead of the Consul catalog
            # fallback, so Consul teardown does not strand cluster joins.
            # Persisted raft peers still take precedence once formed.
            server_join = {
              retry_join = cfg.retryJoin;
            };

            default_scheduler_config = {
              scheduler_algorithm = "spread";
              memory_oversubscription_enabled = true;
            };

          };

          consul = {
            enabled = true;

            task_identity = {
              aud = [ "consul.io" ];
              ttl = "1h";
            };
            service_identity = {
              aud = [ "consul.io" ];
              ttl = "1h";
            };
          };
        };
      };

      # LAN exposure after the lockdown (wireguard-mesh-plan phase 5):
      # RPC 4647 and serf 4648 only ever carry mesh-addressed traffic (peers
      # dial the advertised wg0 IPs), and clients are scraped over the mesh,
      # so none of them get LAN rules — wg0 is a trusted interface
      # (roles/mesh.nix). The one exception is the server API: 4646 on the
      # LAN IP is the break-glass UI/CLI path for when traefik, and thus
      # nomad.bytemonkey.org, is down — https://<server>.home.arpa:4646,
      # SAN-matched via *.home.arpa (nomad/env-prod.fish, bin/alloc-stream).
      networking.firewall.allowedTCPPorts = [ 4646 ];
    })

    (mkIf cfg.enableClient {
      # Nomad client config.
      services.nomad = {
        enableDocker = true;

        settings = {
          client = {
            enabled = true;
            alloc_dir = mkIf (cfg.client.allocDir != null) cfg.client.allocDir;
            cni_path = "${pkgs.cni-plugins}/bin";

            # Ports whose network stanza sets host_network = "mesh" bind
            # on wg0 only (wireguard-mesh-plan phase 2).
            host_network = mkIf (self ? ip.wg) {
              mesh = { interface = catalog.mesh.interface; };
            };

            host_volume = mkIf (cfg.client.hostVolumes != { }) (
              mapAttrs (name: entry: {
                inherit (entry) path;
                read_only = entry.readOnly;
              }) cfg.client.hostVolumes
            );

            host_volumes_dir = mkIf (cfg.client.volumesDir != null) cfg.client.volumesDir;

            meta = cfg.client.meta;

            # Explicit server discovery (consul-removal-plan phase 0):
            # clients find servers via the mesh IP list instead of the
            # Consul catalog, the only Consul-independent discovery path.
            server_join = {
              retry_join = cfg.retryJoin;
            };
          };

          telemetry = {
            publish_allocation_metrics = true;
            publish_node_metrics = true;
          };

          # Nomad client requires client cert if not also a server.
          tls.verify_https_client = mkDefault true;

          plugin.docker = {
            config = {
              # Defaults + net_raw; ping is useful in a home lab.
              allow_caps = [
                "audit_write"
                "chown"
                "dac_override"
                "fowner"
                "fsetid"
                "kill"
                "mknod"
                "net_bind_service"
                "net_raw"
                "setfcap"
                "setgid"
                "setpcap"
                "setuid"
                "sys_chroot"
              ];

              extra_labels = [
                "job_name"
                "task_group_name"
                "task_name"
                "namespace"
                "node_name"
              ];

              gc = {
                image_delay = "60m";
              };

              volumes = {
                enabled = true;
              };
            };
          };
        };
      };

      systemd.services.nomad = {
        after = [ "remote-fs.target" ];
      };

      fileSystems = {
        "/mnt/nomad-volumes" = {
          device = "192.168.1.10:/mnt/red-ssd/cluster/nomad/volumes";
          fsType = "nfs";
          options = [
            "x-systemd.automount"
            "noauto"
          ];
        };
      };
    })
  ];
}

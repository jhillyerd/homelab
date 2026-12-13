# NFS path monitoring: ICMP + TCP probes from every nomad client to the
# NAS (mininas) and the gateway, scraped by Prometheus on the metrics host
# via /probe. See nfs-path-monitoring-plan in jhillyerd/planning.
#
# quirk: quay.io is not mirrored, so the tag is pinned and bumped by hand.
job "blackbox-exporter" {
  datacenters = ["skynet"]
  type        = "system"

  constraint {
    attribute = "${attr.kernel.name}"
    value     = "linux"
  }

  constraint {
    attribute = "${attr.kernel.arch}"
    value     = "x86_64"
  }

  group "exporter" {
    network {
      mode = "host"

      # Static so Prometheus can target each client by mesh IP:
      # <catalog.nodes.*.ip.wg>:9115 (consul-removal-plan phase 1;
      # was blackbox-exporter.service.consul:9115).
      #
      # host_network = "mesh" publishes the port on wg0 instead of the
      # default host network's address (the LAN IP, e.g.
      # 192.168.133.1), so the mesh-IP scrape targets actually connect.
      # Same pattern as grafana/forgejo/nix-cache (wireguard-mesh
      # phase 3).
      port "http" {
        static       = 9115
        to           = 9115
        host_network = "mesh"
      }
    }

    service {
      name     = "blackbox-exporter"
      provider = "nomad" # consul-removal-plan phase 1: stop registering with Consul
      port     = "http"

      check {
        name     = "blackbox-exporter metrics"
        type     = "http"
        path     = "/metrics"
        interval = "30s"
        timeout  = "3s"
      }
    }

    task "exporter" {
      driver = "docker"

      config {
        image = "quay.io/prometheus/blackbox-exporter:v0.28.0"
        ports = ["http"]

        # ICMP probes need raw sockets; net_raw is already in the docker
        # driver capability allowlist (roles/nomad.nix).
        cap_add = ["NET_RAW"]

        mount {
          type     = "bind"
          source   = "secrets/blackbox.yml"
          target   = "/etc/blackbox_exporter/config.yml"
          readonly = true
        }
      }

      template {
        data = <<EOT
modules:
  # Measure loss/RTT from each client to the NAS. If the gateway target
  # degrades the same way, the problem is client->router; if only the NAS
  # target degrades, it is the router->NAS segment or the NAS itself.
  icmp:
    prober: icmp
    icmp:
      preferred_ip_protocol: ip4
      ip_protocol_fallback: false

  # TCP connect to the nfsd port catches thread starvation that leaves
  # ICMP clean.
  tcp_connect:
    prober: tcp
    tcp:
      preferred_ip_protocol: ip4
      ip_protocol_fallback: false
EOT
        destination = "secrets/blackbox.yml"
      }

      resources {
        cpu    = 100 # MHz
        memory = 64 # MB
      }

      logs {
        max_files     = 5
        max_file_size = 10
      }
    }
  }
}

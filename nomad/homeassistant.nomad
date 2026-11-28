job "homeassistant" {
  datacenters = [ "skynet" ]
  type = "service"

  constraint {
    attribute = "${attr.kernel.name}"
    value = "linux"
  }

  constraint {
    attribute = "${attr.kernel.arch}"
    value = "x86_64"
  }

  # Service discovery is Nomad-native (wireguard-mesh-plan phase 4): the
  # Consul Connect sidecars are gone and every service port binds wg0 only
  # (host_network = "mesh"), so cross-group traffic is encrypted and nothing
  # is exposed on the LAN.
  #
  # HA's zwave_js and wyoming integrations are UI config entries
  # (.storage/core.config_entries) pointing at localhost:{3000,10200,10300}
  # -- the old Connect upstream bind ports -- and cannot read env vars. They
  # are left as-is: the `uplinks` task in the homeassistant group forwards
  # those localhost ports to wherever Nomad currently schedules the
  # upstreams, resolved through nomadService templates. Placement stays free
  # (apart from the pre-existing sonos/zwave device constraints below); when
  # an upstream moves, only the forwarder restarts and HA reconnects.

  group "homeassistant" {
    count = 1

    # Pinned to the zwave host: configuration.yaml's sonos advertise_addr
    # names nc-um350-1.home.arpa (LAN speakers call back to the static
    # sonos port on this node), and a reschedule would silently break
    # Sonos. Keep in sync with advertise_addr if this ever moves.
    constraint {
      attribute = "${attr.unique.hostname}"
      value     = "nc-um350-1"
    }

    network {
      mode = "bridge"
      # UI + REST/WS API on wg0 only: traefik and nodered dial the
      # encrypted mesh (nodered via its own uplinks forwarder).
      port "http" {
        to           = "8123"
        host_network = "mesh"
      }
      # sonos stays on the default (LAN) network: speakers are not mesh
      # members and call back to this port (advertise_addr in
      # configuration.yaml points them at nc-um350-1.home.arpa).
      port "sonos" { static = "1400" }
    }

    service {
      name     = "homeassistant"
      port     = "http"
      provider = "nomad"

      tags = [
        "traefik",
        "traefik.enable=true",
        "traefik.http.routers.homeassistant.entrypoints=websecure",
        "traefik.http.routers.homeassistant.rule=Host(`homeassistant.bytemonkey.org`)",
        "traefik.http.routers.homeassistant.tls.certresolver=letsencrypt",
      ]

      check {
        name     = "Home Assistant HTTP Check"
        type     = "http"
        path     = "/"
        interval = "30s"
        timeout  = "5s"
      }
    }

    task "homeassistant" {
      driver = "docker"

      config {
        image = "ghcr.io/home-assistant/home-assistant:2026.10.2"
        ports = [ "http", "sonos" ]

        mount {
          type = "bind"
          source = "/mnt/nomad-volumes/homeassistant/data"
          target = "/config"
          readonly = false
        }
      }

      env {
        TZ = "America/Los_Angeles"
      }

      resources {
        cpu = 300 # MHz
        memory = 1024 # MB
      }
    }

    # Replaces the Connect sidecar's upstream bindings. Shares the group's
    # network namespace, so HA's existing localhost:{3000,10200,10300}
    # config entries keep working. The template re-renders (and restarts this
    # task only) whenever an upstream's address or port changes.
    task "uplinks" {
      driver = "docker"

      config {
        image      = "alpine/socat:1.8.0.3"
        entrypoint = [ "/bin/sh", "-c" ]
        args = [ <<-EOT
          # Wait until every upstream is registered before binding.
          while true; do
            [ -f /local/uplinks.env ] && . /local/uplinks.env
            [ -n "$ZWAVE_ADDR" ] && [ -n "$PIPER_ADDR" ] && [ -n "$WHISPER_ADDR" ] && break
            sleep 5
          done
          socat TCP4-LISTEN:3000,bind=127.0.0.1,fork,reuseaddr TCP:"$ZWAVE_ADDR" &
          socat TCP4-LISTEN:10200,bind=127.0.0.1,fork,reuseaddr TCP:"$PIPER_ADDR" &
          socat TCP4-LISTEN:10300,bind=127.0.0.1,fork,reuseaddr TCP:"$WHISPER_ADDR" &
          wait
        EOT
        ]
      }

      template {
        data = <<-EOT
          {{ range nomadService "zwavejs-ws" }}ZWAVE_ADDR={{ .Address }}:{{ .Port }}
          {{ end }}{{ range nomadService "piper-wyoming" }}PIPER_ADDR={{ .Address }}:{{ .Port }}
          {{ end }}{{ range nomadService "whisper-wyoming" }}WHISPER_ADDR={{ .Address }}:{{ .Port }}
          {{ end }}
        EOT
        destination = "local/uplinks.env"
        change_mode = "restart"
      }

      # A forwarder hiccup must never take HA down with it: retry
      # indefinitely instead of the default two-strikes-and-fail.
      restart {
        attempts = 30
        interval = "1h"
        delay    = "5s"
        mode     = "delay"
      }

      resources {
        cpu = 50 # MHz
        memory = 32 # MB
      }
    }
  }

  group "piper" {
    count = 1

    network {
      mode = "bridge"
      port "wyoming" {
        to           = 10200
        host_network = "mesh"
      }
    }

    service {
      name     = "piper-wyoming"
      port     = "wyoming"
      provider = "nomad"

      tags = ["wyoming"]

      check {
        name     = "Piper TCP Check"
        type     = "tcp"
        port     = "wyoming"
        interval = "30s"
        timeout  = "2s"
      }
    }

    task "piper" {
      driver = "docker"

      config {
        image = "lscr.io/linuxserver/piper:1.4.0"
        ports = [ "wyoming" ]

        mount {
          type = "bind"
          source = "/mnt/nomad-volumes/homeassistant/piper"
          target = "/config"
          readonly = false
        }
      }

      env {
        PUID = 3003
        PGID = 3003
        TZ = "America/Los_Angeles"
        PIPER_VOICE = "en_US-ryan-medium"
      }

      resources {
        cpu = 2000 # MHz
        memory = 200 # MB
      }
    }
  }

  group "whisper" {
    count = 1

    network {
      mode = "bridge"
      port "wyoming" {
        to           = 10300
        host_network = "mesh"
      }
    }

    service {
      name     = "whisper-wyoming"
      port     = "wyoming"
      provider = "nomad"

      tags = ["wyoming"]

      check {
        name     = "Whisper TCP Check"
        type     = "tcp"
        port     = "wyoming"
        interval = "30s"
        timeout  = "2s"
      }
    }

    task "faster-whisper" {
      driver = "docker"

      config {
        image = "linuxserver/faster-whisper:3.1.0"
        ports = [ "wyoming" ]

        mount {
          type = "bind"
          source = "/mnt/nomad-volumes/homeassistant/whisper"
          target = "/config"
          readonly = false
        }
      }

      env {
        PUID = 3003
        PGID = 3003
        TZ = "America/Los_Angeles"
        WHISPER_MODEL = "tiny"
        WHISPER_LANG = "en"
        #WHISPER_BEAM = 5
      }

      resources {
        cpu = 8000 # MHz
        memory = 1000 # MB
      }
    }
  }

  group "zwavejs" {
    count = 1

    constraint {
      attribute = "${meta.zwave}"
      value = "aeotec"
    }

    update {
      # Canary is not compatible with sticky ephemeral_disk.
      canary = 0
      auto_promote = false
      auto_revert = true
      healthy_deadline = "5m"
      progress_deadline = "10m"
    }

    network {
      mode = "bridge"
      # Both ports wg0-only: HA dials the driver websocket over the mesh
      # (through the homeassistant group's uplinks forwarder) and traefik
      # serves the UI from it.
      port "http" {
        to           = 8091
        host_network = "mesh"
      }
      port "ws" {
        to           = 3000
        host_network = "mesh"
      }
    }

    service {
      name     = "zwavejs-ui"
      port     = "http"
      provider = "nomad"

      tags = [
        "http",
        "traefik.enable=true",
        "traefik.http.routers.zwavejs-ui.entrypoints=websecure",
        "traefik.http.routers.zwavejs-ui.rule=Host(`zwavejs.bytemonkey.org`)",
        "traefik.http.routers.zwavejs-ui.tls.certresolver=letsencrypt",
      ]

      check {
        name = "ZwaveJS HTTP Check"
        type = "http"
        path = "/"
        interval = "10s"
        timeout = "2s"
      }
    }

    service {
      name     = "zwavejs-ws"
      port     = "ws"
      provider = "nomad"

      tags = ["websocket"]

      check {
        name     = "ZwaveJS WS TCP Check"
        type     = "tcp"
        port     = "ws"
        interval = "30s"
        timeout  = "2s"
      }
    }

    task "zwavejs" {
      driver = "docker"

      config {
        image = "zwavejs/zwave-js-ui:11.25.2"
        ports = ["http", "ws"]

        mount {
          type = "bind"
          source = "/mnt/nomad-volumes/homeassistant/zwavejs"
          target = "/usr/src/app/store"
          readonly = false
        }

        devices = [
          {
            host_path = "/dev/serial/by-id/usb-0658_0200-if00"
            container_path = "/dev/zwave"
          }
        ]
      }

      env {
        SESSION_SECRET = "itreallydoesntmatter"
      }

      resources {
        cpu = 200 # MHz
        memory = 384 # MB
      }

      logs {
        max_files = 10
        max_file_size = 5
      }
    }
  }
}

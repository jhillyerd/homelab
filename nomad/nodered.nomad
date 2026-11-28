job "nodered" {
  datacenters = ["skynet"]
  type = "service"

  group "nodered" {
    count = 1

    network {
      mode = "bridge"
      port "http" { to = 1880 }
    }

    # Nomad-native registration (wireguard-mesh-plan phase 4); the Connect
    # sidecar is gone. The HA server node in the flow config still dials
    # http://localhost:8123 -- its old upstream bind port -- and is left
    # as-is: the `uplinks` task below forwards that to wherever Nomad
    # currently schedules the homeassistant service.
    service {
      name     = "nodered-http"
      port     = "http"
      provider = "nomad"

      tags = [
        "http",
        "traefik.enable=true",
        "traefik.http.routers.nodered-http.entrypoints=websecure",
        "traefik.http.routers.nodered-http.rule=Host(`nodered.bytemonkey.org`)",
        "traefik.http.routers.nodered-http.tls.certresolver=letsencrypt",
      ]

      check {
        name = "HTTP Check"
        type = "http"
        path = "/"
        interval = "10s"
        timeout = "2s"
      }
    }

    task "nodered" {
      driver = "docker"
      user = "3003"

      config {
        image = "nodered/node-red:4.1.8"
        ports = ["http"]

        mount {
          type     = "bind"
          source   = "/mnt/nomad-volumes/nodered"
          target   = "/data"
          readonly = false
        }
      }

      resources {
        cpu = 200 # MHz
        memory = 256 # MB
        memory_max = 512 # MB
      }

      logs {
        max_files = 10
        max_file_size = 5
      }

      env {
        TZ = "America/Los_Angeles"
      }

      template {
        data = "NODE_RED_CREDENTIAL_SECRET={{ with nomadVar \"nomad/jobs/nodered\" }}{{ .credential }}{{ end }}"
        destination = "secrets/nodered.env"
        env = true
      }
    }

    # Replaces the Connect sidecar's upstream to homeassistant-api. Shares
    # the group's network namespace so nodered's localhost:8123 keeps
    # working; restarts alone when HA's address or port changes.
    task "uplinks" {
      driver = "docker"

      config {
        image      = "alpine/socat:1.8.0.3"
        entrypoint = [ "/bin/sh", "-c" ]
        args = [ <<-EOT
          while true; do
            [ -f /local/uplinks.env ] && . /local/uplinks.env
            [ -n "$HA_ADDR" ] && break
            sleep 5
          done
          socat TCP4-LISTEN:8123,bind=127.0.0.1,fork,reuseaddr TCP:"$HA_ADDR" &
          wait
        EOT
        ]
      }

      template {
        data = <<-EOT
          {{ range nomadService "homeassistant" }}HA_ADDR={{ .Address }}:{{ .Port }}
          {{ end }}
        EOT
        destination = "local/uplinks.env"
        change_mode = "restart"
      }

      # Never let a forwarder hiccup fail the whole group.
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
}

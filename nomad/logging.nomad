job "logging" {
  datacenters = ["skynet"]
  type = "system"

  constraint {
    attribute = "${attr.kernel.name}"
    value     = "linux"
  }

  update {
    min_healthy_time = "10s"
    healthy_deadline = "5m"
    progress_deadline = "10m"
    auto_revert = true
  }

  group "logging" {
    count = 1

    restart {
      attempts = 3
      interval = "10m"
      delay = "30s"
      mode = "fail"
    }

    network {
      port "api" {
        to = 8686
      }
    }

    # docker socket volume
    volume "docker-sock" {
      type = "host"
      source = "docker-sock-ro"
      read_only = true
    }

    ephemeral_disk {
      size    = 500
      sticky  = true
    }

    task "vector" {
      driver = "docker"

      config {
        image = "timberio/vector:0.57.0-alpine"
        ports = ["api"]
      }

      # docker socket volume mount
      volume_mount {
        volume = "docker-sock"
        destination = "/var/run/docker.sock"
        read_only = true
      }

      # Vector won't start unless the sinks(backends) configured are healthy
      env {
        VECTOR_CONFIG = "local/vector.toml"
        VECTOR_REQUIRE_HEALTHY = "true"
      }

      resources {
        cpu    = 500 # MHz
        memory = 128 # MB
      }

      # template with Vector's configuration
      template {
        destination = "local/vector.toml"
        change_mode   = "signal"
        change_signal = "SIGHUP"
        # overriding the delimiters to [[ ]] to avoid conflicts with Vector's native templating, which also uses {{ }}
        left_delimiter = "[["
        right_delimiter = "]]"
        data=<<EOH
          data_dir = "alloc/data/vector/"
          [api]
            enabled = true
            address = "0.0.0.0:8686"
          [sources.logs]
            type = "docker_logs"
          [sinks.out]
            type = "console"
            inputs = [ "logs" ]
            encoding.codec = "json"
          [sinks.loki]
            type = "loki"
            inputs = ["logs"]
            endpoint = "http://metrics.home.arpa:3100"
            encoding.codec = "json"
            healthcheck.enabled = true
            # remove fields that have been converted to labels to avoid having the field twice
            remove_label_fields = true
          [sinks.loki.labels]
            forwarder = 'vector'
            app_name = 'nomad_docker'
            job = 'job_{{ label."com.hashicorp.nomad.job_name" }}'
            task = 'task_{{ label."com.hashicorp.nomad.task_name" }}'
            group = 'group_{{ label."com.hashicorp.nomad.task_group_name" }}'
            node = 'node_{{ label."com.hashicorp.nomad.node_name" }}'
        EOH
      }

      service {
        provider = "nomad" # consul-removal-plan phase 1: was defaulting to Consul

        check {
          port     = "api"
          type     = "http"
          path     = "/health"
          interval = "30s"
          timeout  = "5s"
        }
      }

      kill_timeout = "30s"
    }
  }
}

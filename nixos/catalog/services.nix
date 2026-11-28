{
  consul,
  nomad,
}:
{
  # The services block populates my dashboard and configures the load balancer.
  #
  # The key-name of each service block is mapped to an internal domain name
  # <key>.bytemonkey.org and an external domain name <key>.x.bytemonkey.org.
  #
  # If the `lb` section is unspecified, then it is assumed the configuration
  # has been provided by tags in consul. Untagged services can be specified
  # using the dash.(host|port|proto|path) attributes.
  #
  # Authelia is configured to deny by default; services will need to be
  # configured there before being available externally.
  #
  # `dash.icon` paths can be found in https://github.com/homarr-labs/dashboard-icons
# (formerly walkxcode/dashboard-icons)
  agent-zero = {
    title = "Agent Zero";

    dns.intCname = true;
    dns.extCname = false;

    dash.icon = "svg/anything-llm.svg";

    lb.backendUrls = [ "http://agent-zero.home.arpa" ];
    lb.auth = "external";
  };

  auth = {
    title = "Authelia";
    external = true;

    dns.intCname = true;
    dns.extCname = true;

    lb.backendUrls = [ "http://127.0.0.1:9091" ];
    lb.auth = "none";
  };

  bifrost = {
    title = "Bifrost";

    dns.intCname = true;

    # TODO: swap for a bifrost icon when dashboard-icons adds one.
    dash.icon = "svg/openai.svg";

    # Note: routing handled by traefik tags in nomad/bifrost.nomad.
  };

  consul = {
    title = "Consul";

    dns.intCname = true;

    dash.icon = "svg/consul.svg";

    lb.backendUrls = map (ip: "http://${ip}:8500") consul.servers;
    lb.sticky = true;
    lb.auth = "external";
  };

  dash = {
    title = "Dashboard";
    dns.intCname = true;
    lb.backendUrls = [ "http://127.0.0.1:12701" ];
  };

  fluidd = {
    title = "Ender 3";
    dns.intCname = true;
    dash.icon = "svg/fluidd.svg";
    lb.backendUrls = [ "http://msdde3.home.arpa" ];
  };

  forgejo = {
    title = "Forgejo";

    dns.intCname = true;
    dns.extCname = false;

    dash.icon = "svg/forgejo.svg";
    # Note: external + auth handled by labels.
  };

  git = {
    # Used by forgejo SSH.
    title = "Git";
    dns.intCname = true;
  };

  grafana = {
    title = "Grafana";

    dns.intCname = true;
    dns.extCname = true;

    dash.icon = "svg/grafana.svg";
    # Note: external + auth handled by labels.
  };

  hermes = {
    title = "Hermes";

    dns.intCname = true;

    dash.icon = "svg/hermes.svg";

    # No lb.auth: the gateway's own dashboard sign-in gate covers the
    # webapp on its non-loopback bind. Do not expose externally.
    lb.backendUrls = [ "http://hermes.home.arpa:9120" ];
  };

  hindsight = {
    title = "Hindsight";

    dns.intCname = true;

    # No SVG upstream yet, PNG-only (verified against the locked icons input).
    dash.icon = "png/hindsight.png";
    # Note: routing handled by traefik tags in nomad/hindsight.nomad.
  };

  hindsight-api = {
    title = "Hindsight API";

    dns.intCname = true;
    # Memory banks live behind this endpoint; keep it out of the dashboard.
  };

  homeassistant = {
    title = "Home Assistant";

    dns.intCname = true;

    dash.icon = "svg/home-assistant.svg";
  };

  inbucket = {
    title = "Inbucket";
    dns.intCname = true;
    dash.icon = "svg/gmail.svg";
  };

  jellyfin = {
    title = "Jellyfin";

    dash.icon = "svg/jellyfin.svg";
    dash.host = "mininas.bytemonkey.org";
    dash.port = 8096;
    dash.proto = "http";
  };

  kandev = {
    title = "Kandev";
    dns.intCname = true;
    dash.icon = "svg/kasten-k10.svg";
    # Note: routing handled by traefik tags in nomad/kandev.nomad.
  };

  llm = {
    title = "Llama";
    dns.intCname = true;
    dash.icon = "svg/ollama.svg";

    lb.backendUrls = [
      "http://fractal.home.arpa:8000"
    ];
  };

  mininas = {
    title = "miniNAS";
    dash.icon = "svg/truenas.svg";
    dash.host = "mininas.bytemonkey.org";
  };

  nix-cache = {
    title = "Nix Cache";

    dns.intCname = true;

    # Internal-only substituter proxy; routing handled by traefik tags in
    # nomad/nix-cache.nomad. Not on the dashboard.
  };

  nexus = {
    title = "Nexus";

    dns.intCname = true;

    # Stand-in: dashboard-icons' "nexus" is Sonatype's repository logo; swap
    # if upstream ever ships one for jhillyerd/nexus.
    dash.icon = "svg/nexus.svg";

    # No lb.auth: the app has its own sign-in (cookie sessions) plus the
    # NEXUS_UI_TOKEN-gated API. Internal only, do not expose externally.
    lb.backendUrls = [ "http://nexus.home.arpa:8080" ];
  };

  nodered = {
    title = "Node-RED";
    dns.intCname = true;
    dash.icon = "svg/node-red.svg";
  };

  nomad = {
    title = "Nomad";
    external = true;

    dns.intCname = true;
    dns.extCname = true;

    dash.icon = "svg/nomad.svg";

    lb.backendUrls = map (ip: "https://${ip}:4646") nomad.servers;
    lb.sticky = true;
    lb.auth = "external";
  };

  proxmox = {
    title = "Proxmox VE";
    dns.intCname = true;
    dash.icon = "png/proxmox.png";

    lb.backendUrls = [
      "https://192.168.128.10:8006"
      "https://192.168.128.13:8006"
      "https://192.168.128.14:8006"
    ];
    lb.sticky = true;
  };

  radarr = {
    title = "Radarr";
    dns.intCname = true;
    dash.icon = "svg/radarr.svg";

    lb.backendUrls = [ "http://mininas.bytemonkey.org:30025" ];
  };

  sonarr = {
    title = "Sonarr";
    dns.intCname = true;
    dash.icon = "svg/sonarr.svg";

    lb.backendUrls = [ "http://mininas.bytemonkey.org:30113" ];
  };

  search = {
    title = "SearXNG";
    dns.intCname = true;
    dash.icon = "svg/searxng.svg";
  };

  syncthing = {
    title = "Syncthing";

    dns.intCname = true;
    dns.extCname = false;

    dash.icon = "svg/syncthing.svg";
    # Note: external + auth handled by labels.
  };

  traefik = {
    title = "Traefik";

    dns.intCname = true;

    dash.icon = "svg/traefik.svg";
    dash.host = "traefik.bytemonkey.org";
    dash.path = "/dashboard/";
  };

  unifi = {
    title = "UniFi";
    external = true;

    dns.intCname = true;
    dns.extCname = true;

    dash.icon = "png/unifi.png";

    lb.backendUrls = [ "https://192.168.131.7:11443" ];
    lb.auth = "external";
  };

  zwavejs = {
    title = "Z-Wave JS";

    dns.intCname = true;

    dash.icon = "png/zwavejs2mqtt.png";
  };
}

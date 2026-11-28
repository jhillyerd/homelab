let
  # Users
  james-skynet = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGKG8scDbgNAwAfeKg76EfMHlaJOVzXMdcAKX9IInudG";
  james-boss = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILMUS8WdTqKJ5zH4o/grh0UgBRpmyo9f1o4pELqq23y/";
  james-ryzen = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICAXHtE9NI16ZPNSKF6Cn0JNJS6fTNQYduerVmVa6WKY";
  james-nix-ryzen = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICJoH0p+6iSISUAqRO8+6+uvQWpjaP0eQjDeGAXIYUI6";
  users = [
    james-skynet
    james-boss
    james-ryzen
    james-nix-ryzen
  ];

  # Node host keys, indexed by catalog node name (see catalog/nodes.nix).
  hostKeys = {
    agent-zero = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOeMONJSXhs+Ydp9wx7fbBnacM9V30HwgRWhHHg09VeN";
    boss = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIO1L6/RnWa8jBLfre3EQm4pCQ4fpObmj4GrqMarpuDNM";
    carbon = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBUT6FrpCKiRIGuzQQnl28ohDYfrt+SxvPMmSfWm15I0";
    ci-runner1 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJnOeW75UezreS51pqSHleYjx7tNg67Nv34rh5/dJLiZ";
    fastd = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEhFOgRRiQp/P/amORoCK7woLM8koTmDCCNA+9+/ThrY";
    fractal = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHiazL5O3J6rnNk9zX484FCKnVGWsRDJIwhKub2dUp38";
    game = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINwJjb9823qVwZPp95MrfTekFoMtHPeybTRbogwi6B24";
    hermes = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJ01PSNkesday4JTlDOcOFQLQVI7P9ePZ5OlZGItG+Wz";
    metrics = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAthVAxIOvyRWkUlxH19erBZGNC6LCW1IAFE+1T4AxGL";
    nexus = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIClIgM3HF91KXLUhD+TxzFyn65RZ/IwbfEyL0zIBm997";
    nix-ryzen = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPO18qRQvPfbyWYkG5J5K1T1NbCw4Y7QeeRhdQG8CzI5";
    scratch = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIO9E9qftUIsznkjQXN9Bwov9bme0ZPD9fd704XwChrtV";
    web = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICHzyS01Xs/BFkkwlIa+F3K/23yw/9GE/NFcachriRgl";
    witness = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAXoEYcViLYLHXZRThjTh61ZA43DS2lCCbJa5EXbFAwc";
    nc-um350-1 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMY7Sz0qZCTg2rJNZ1SX61eMosZwPyh0Mq8+kxp5AB31";
    nc-um350-2 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKmHTTSRM1PuZ45KXJACZhJc1GAgcT9i+QCClo6sV88R";
    nc-virt-1 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHY+llyPw11hCagbnJiXTmzO/FfHydVRIFmDRseGLTOd";
  };

  home-nodes = map (n: hostKeys.${n}) [
    "agent-zero"
    "boss"
    "carbon"
    "fastd"
    "fractal"
    "game"
    "hermes"
    "metrics"
    "nexus"
    "nix-ryzen"
    "scratch"
    "web"
  ];

  runner-nodes = map (n: hostKeys.${n}) [
    "ci-runner1"
    "scratch"
  ];

  nomad-cluster = map (n: hostKeys.${n}) [
    "nc-um350-1"
    "nc-um350-2"
    "nc-virt-1"
    "web"
    "witness"
  ];

  group = {
    common = users ++ home-nodes ++ nomad-cluster ++ runner-nodes;
    home = users ++ home-nodes;
    nomad = users ++ nomad-cluster;
    runners = users ++ runner-nodes;
  };

  # Mesh membership comes from the node catalog: every node with ip.wg gets
  # a per-host secret rule. Dummy system arg — nodes.nix only reads
  # system.x86_64-linux.
  catalog = import ../catalog/nodes.nix { system = { x86_64-linux = "x86_64-linux"; }; };
  meshNodes = builtins.concatLists (builtins.attrValues (builtins.mapAttrs
    (name: node: if node ? ip.wg then [ name ] else [ ])
    catalog));

  # Per-host secret rules: <prefix>-<node>.age, decryptable only by that
  # node and the user keys.
  perHostSecrets = prefix: names:
    builtins.listToAttrs (map (name: {
      name = "${prefix}-${name}.age";
      value.publicKeys = users ++ [ hostKeys.${name} ];
    }) names);
in
{
  # Common
  "influxdb-telegraf.age".publicKeys = group.common;
  "tailscale.age".publicKeys = group.common;
  "wifi-env.age".publicKeys = group.common;

  # Home
  "cloudflare-dns-api.age".publicKeys = group.home;
  "hermes-env.age".publicKeys = group.home;
  "influxdb-admin.age".publicKeys = group.home;
  "influxdb-homeassistant.age".publicKeys = group.home;
  "consul-metrics-token.age".publicKeys = group.home;
  "mqtt-admin.age".publicKeys = group.home;
  "mqtt-clock.age".publicKeys = group.home;
  "mqtt-sensor.age".publicKeys = group.home;
  "mqtt-zwave.age".publicKeys = group.home;
  "nexus-env.age".publicKeys = group.home;
  "nexus-pg-password.age".publicKeys = group.home;
  "theforest-environment.age".publicKeys = group.home;

  # Nomad cluster
  "consul-encrypt.age".publicKeys = group.nomad;
  "consul-agent-token.age".publicKeys = group.nomad;
  "nomad-encrypt.age".publicKeys = group.nomad;
  "nomad-consul-token.age".publicKeys = group.nomad;
  "nomad-server-client-key.age".publicKeys = group.nomad;
  "skynet-server-consul-0-key.pem.age".publicKeys = group.nomad;
  "traefik-nomad-token.age".publicKeys = group.nomad;

  # Runners.
  "gitea-runner-token.age".publicKeys = group.runners;

  # Specific hosts.
  "syncoid-ssh-key.age".publicKeys = users ++ [ hostKeys.fastd ];
} // perHostSecrets "mesh-wg-key" meshNodes

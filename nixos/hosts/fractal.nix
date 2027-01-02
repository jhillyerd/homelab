{
  lib,
  pkgs,
  self,
  util,
  ...
}:
{
  imports = [
    ../common
    ../common/onprem.nix
    # Static cluster addressing from the catalog (see nixos/lib/util.nix).
    (util.mkClusterNetwork self "enp5s0")
  ];

  roles.workstation.enable = true;
  roles.telegraf.nvidia_smi = true;

  environment.systemPackages = with pkgs; [
    nvtopPackages.nvidia
  ];

  virtualisation = {
    docker.enable = lib.mkForce false;
    containers.enable = true;
    podman = {
      enable = true;
      defaultNetwork.settings.dns_enabled = true;
    };

    oci-containers = {
      containers = {
        vllm = {
          # Qwen4-35B-A3B (Dec 2026) on fractal's RTX 3090 24 GB. The official
          # checkpoints need >= 40 GB of VRAM (FP8), so this is the Ampere
          # build DamiaPoquet/Qwen4-35B-A3B-Ampere-W4W8-Universal: AutoRound
          # W4A16 routed experts, W8 lm_head / GDN out_proj, BF16 floor, and
          # Qwen's FP8 n-gram (PLE) table served from disk -- 18.9 GiB of
          # weights on the GPU text-only, KL 0.089 vs BF16.
          #
          # Every flag and env var below is that card's verified single-3090
          # command, benchmarked at the same 300 W cap hw/asus-x570p.nix
          # applies (42/42 cells, 0 OOMs, 0 preemptions, contexts to 440K).
          # Re-validate against the card before changing any of them alone.
          #
          # Replaces the Qwen3.6 EXL3 stack (vLLM 0.31.0 + exllamav3 +
          # OrcaSAQ2 + qwen38_exl3_vision plugins, custom image built on
          # fractal; in git history). Qwen4 is native vLLM, hence a stock
          # image again. It landed after the v0.35.0 cut, so this first ran
          # on the nightly the card benchmarked (f07ca063, 2026-12-08);
          # v0.36.0 is a strict superset of that (556 commits ahead, 0
          # behind). Pinned by digest so a re-pushed tag cannot change the
          # engine under the flags below.
          #
          # The numbers in this block are the card's, measured on that
          # nightly -- not yet re-measured on fractal under v0.36.0. Of the
          # commits in between, the ones touching this memory profile add
          # headroom: MTP's throwaway embed_tokens/lm_head (1.20 GiB here)
          # no longer count against KV sizing (#72846), and the cold-start
          # compile peak stays out of the profile (#54209).
          image = "vllm/vllm-openai:v0.36.0@sha256:690e6f539ad5745f0637f6eb0aff180733778e80c3a15fbed66952b131456aa2";
          ports = [ "8000:8000" ];

          environment = {
            # Card's env, all load-bearing:
            #   - LAZY module loading + the NCCL_* pair reclaim ~2.95 GiB of
            #     idle TP=1 NCCL buffers on CUDA 13.
            #   - layerwise reload lowers peak memory during weight load.
            #   - SPARSE_INDEXER_MAX_LOGITS_MB: the QSA indexer's prefill
            #     scratch (512 MiB by default) is not counted at startup and
            #     OOMs on the first long prompt without this cap.
            #   - gc_threshold replaces the old expandable_segments; the
            #     HiSparse offload connector cannot run with those.
            #   - HUMMING int8 inputs = W4A8 experts on Ampere's INT8 tensor
            #     cores: ~15-20% faster prefill and 6-9% more at 4 concurrent
            #     requests than humming W4A16, for 5-7% less single-stream
            #     decode. Remove it for W4A16.
            CUDA_MODULE_LOADING = "LAZY";
            NCCL_BUFFSIZE = "1048576";
            NCCL_MAX_NCHANNELS = "1";
            NCCL_MIN_NCHANNELS = "1";
            VLLM_USE_RUST_FRONTEND = "1";
            VLLM_RELOAD_MODE = "layerwise";
            VLLM_SPARSE_INDEXER_MAX_LOGITS_MB = "128";
            PYTORCH_CUDA_ALLOC_CONF = "garbage_collection_threshold:0.85";
            VLLM_HUMMING_INPUT_QUANT_CONFIG = ''{"dtype":"int8"}'';
            # Not from the card: the engine core's registration times out
            # after 600 s while the first start JIT-compiles FlashInfer
            # (official recipe, Known issues). Compiled kernels persist in
            # the cache volume, so this only matters once per FlashInfer
            # version (v0.36.0 bumps it to 0.7.6.post1).
            VLLM_ENGINE_READY_TIMEOUT_S = "3600";
          };

          # Flags are the card's command plus served-model-name and the
          # thinking default:
          #   - --language-model-only: text-only is the verified memory
          #     profile and every consumer (via Bifrost's `fast`
          #     alias) is text. The BF16 vision tower is
          #     ~0.8 GiB more; to serve images drop the flag and re-derive
          #     --kv-cache-memory-bytes.
          #   - KV: a 1.95 GB GPU pool (fp8) plus a 12 GiB pinned host-RAM
          #     prefix tier. Running requests keep their KV on the GPU; the
          #     host tier pays off when long prompts return. Needs that RAM
          #     free on fractal.
          #     Sized via hisparse_config.auto_total_host_mem_gib, not
          #     HiSparseConnector in --kv-transfer-config: vLLM adds an
          #     indexer-cache offload next to the pool and splits the 12
          #     GiB so both hold the same tokens. Measured on v0.36.0:
          #     1,075,968 tokens (467 x 2304-token blocks), 11.29 GiB pool
          #     + 0.71 GiB indexer. The pool is 11 fp8 full-attention layers
          #     (10 + the MTP drafter's) at 11,264 B/token; the indexer tier
          #     is those layers' bf16 128-wide keys at one row per 4 tokens
          #     (704 B/token), which cost the pool 5.8% of the 1,142,784
          #     tokens it held without it. Done the old
          #     way, the QSA indexer cache stayed GPU-only and was evicted
          #     long before the host pool filled, so only prefixes still
          #     resident on the GPU could hit (v0.36.0 warns about this at
          #     startup).
          #   - 262144: what callers were sized for, and a tested row on the
          #     card (52 s cold prefill, 175 tok/s decode). The card goes to
          #     458752; KV sizing does not depend on it.
          #   - 4 seqs / 4096 batched tokens is the card's profile; the KV
          #     budget below was verified with exactly these.
          #   - MTP k=3 on Qwen's 2026-12-07 multi-step drafter (2.65 tokens
          #     per step on the card). Unlike the EXL3 Qwen3.6 stack,
          #     deeper speculation measured faster here.
          #   - --engram-config disk_offload: the 20.5B-parameter n-gram
          #     table (19 GiB) is read from the cache volume rather than
          #     pinned in host RAM.
          #   - reasoning_effort=low: Qwen4 thinks at `high` by default,
          #     longer than callers here wait for. They can raise it or
          #     drop it per request -- the top-level reasoning_effort param (xhigh/high/low, none to
          #     turn thinking off) survives Bifrost, unlike
          #     chat_template_kwargs -- and that overrides cleanly because
          #     the default is the same key (Qwen4 raises on conflicting
          #     enable_thinking / reasoning_effort).
          #   - Sampling defaults come from generation_config, which is
          #     Qwen's thinking-mode recommendation (temp 1.0, top_p 0.95,
          #     top_k 20) and so suits the `low` default. A caller sending
          #     reasoning_effort=none keeps that sampler; Qwen recommends
          #     temp 0.7 / top_p 0.8 / presence 1.5 without thinking, so it
          #     should send those itself.
          #   - served-model-name is what Bifrost's alias for this host
          #     resolves; that mapping lives in the bifrost volume, not here.
          cmd = [
            "DamiaPoquet/Qwen4-35B-A3B-Ampere-W4W8-Universal"
            "--served-model-name" "qwen4-35b-a3b"
            "--trust-remote-code" # Qwen4's tokenizer/processor are remote code
            "--dtype" "bfloat16"
            "--language-model-only"
            "--moe-backend" "humming"
            "--linear-backend" "humming"
            "--engram-config" ''{"disk_offload":true}''
            "--kv-cache-dtype" "fp8"
            "--kv-cache-memory-bytes" "1950000000"
            "--block-size" "2304"
            "--max-model-len" "262144"
            "--max-num-seqs" "4"
            "--max-num-batched-tokens" "4096"
            "--speculative-config" ''{"method":"mtp","num_speculative_tokens":3,"index_share_for_mtp_iteration":true}''
            "--attention-config" ''{"hisparse_config":{"auto_total_host_mem_gib":12}}''
            "--enable-prefix-caching"
            "--enable-auto-tool-choice"
            "--tool-call-parser" "qwen4"
            "--reasoning-parser" "qwen4"
            "--default-chat-template-kwargs" ''{"reasoning_effort":"low"}''
          ];
          # First activation is slow: ~42 GB of weights + n-gram table
          # download into the cache volume, then FlashInfer JIT warm-up. A
          # start that trips a timeout and exits is restarted by podman-vllm
          # (the download resumes), so it degrades to a late start, not a
          # failure.
          volumes = [
            "/data/llama/cache:/root/.cache"
          ];
          devices = [ "nvidia.com/gpu=all" ];
          extraOptions = [
            "--ipc=host"
            "--health-cmd=python3 -c \"import sys, urllib.request as u; sys.exit(0 if u.urlopen('http://localhost:8000/health', timeout=5).status == 200 else 1)\""
            "--health-interval=30s"
            "--health-timeout=10s"
            "--health-retries=3"
            "--health-start-period=30m"
          ];
        };
      };
    };
  };

  fileSystems."/data/llama" = {
    device = "/dev/tank/llama";
    fsType = "ext4";
  };

  networking.firewall.enable = true;
}

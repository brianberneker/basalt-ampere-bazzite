# Basalt Ampere Bazzite

**English** | [فارسی](README.fa.md)

> **Basalt, rekindled for Ampere.**
>
> A local inference engine for large language models - now running on the **RTX 3060** and **RTX 3060 Ti**, two consumer cards that were never meant to carry a 35B model.
>
> 19.6 GiB of weights. 62 GiB of RAM. 90 tokens per second. No cloud.

![Platform](https://img.shields.io/badge/tested%20on-Ubuntu%20%2B%20Bazzite-orange)
![GPU](https://img.shields.io/badge/GPU-RTX%2030%20series%20(Ampere%20sm__86)-76B900?logo=nvidia&logoColor=white)
![Models](https://img.shields.io/badge/validated%20models-2-blue)
![License](https://img.shields.io/badge/license-MIT-green)

**What this repository is:** a Bazzite-focused fork of [Basalt Ampere](https://github.com/eluguzubusi403-byte/basalt-ampere),
which ports Basalt to Ampere (sm_86). It adds an isolated Bazzite installer without changing the engine's kernels.
The original Basalt project and model list are described in [`README.upstream.md`](README.upstream.md); the Ampere
port's measurements and changes are in [`docs/ampere/README.md`](docs/ampere/README.md).

## Which GPUs can run it - RTX 30 and RTX 50 series?

**Both.** The port adds sm_86 support without removing anything, so the same project runs on the older Ampere cards and on the newer Blackwell ones:

| GPU | Architecture | Status with this project |
|---|---|---|
| **RTX 30 series** (3060, 3060 Ti, 3080, ...) | Ampere, sm_86 | ✅ Tested on Ubuntu with two model packs; Qwen4 also tested on Bazzite with an RTX 3090 |
| **RTX 50 series** (5060, 5070, 5080, 5090) | Blackwell, sm_120 | ✅ Expected to work - this is Basalt's original target |

- **RTX 50:** the sm_120-only paths (native FP8 MMA, TMA, PDL) are untouched - the port only opens guards below sm_90. Use the normal upstream build on a 50-series machine.
- **RTX 30:** `cmake/target_arch.cmake` now lists sm_86, and the port was validated on this architecture.
- The same `.basalt` model packs work on both generations (NVFP4 is native on Blackwell).
- Honest caveat: the port has **not** been tested on a 50-series card (the test box is a 3060 + 3060 Ti), and Windows on Ampere is untested. Build for the architecture of the machine you run on (sm_86 or sm_120).

## Technical specifications

| | |
|---|---|
| GPUs | NVIDIA GeForce **RTX 3060 12 GB** + **RTX 3060 Ti 8 GB** - Ampere, sm_86, 28 SMs each |
| PCIe | **Gen3 x16** (measured host-to-device bandwidth 11.0 GB/s) |
| CPU | 2x Intel Xeon E5-2680 v4 - 28 physical cores / 56 threads, AVX2, no AVX-512 |
| RAM | **62 GiB** - smaller than the 86.8 GB Qwen3.8 pack, so that model streams experts from disk |
| Storage | NVMe SSD, ~2.4 GB/s measured read |
| OS | Ubuntu x86-64 on this test box; Qwen4 also tested on Bazzite with an RTX 3090 |
| CUDA | 13.5 toolkit (`/usr/local/cuda-13.5`) |
| GPU power limit | 170 W |
| Validated model packs | `Qwen4-35B-A3B-NVFP4` (34.4 GB) and `Qwen3.8-Flash-Next` (`IQ3_S` 86.8 GB / `UD-IQ3_XXS` 87.6 GB) |
| Not tested | Windows, more than 2 GPUs, tensor mode, RTX 50 series |

## Status at a glance

| | |
|---|---|
| Loads the 19.6 GiB pack on sm_86 | yes |
| Prefill (pp128) | 268 t/s on 1 card, 377 t/s on 2 cards (peer) |
| Decode (conv) | 87 t/s on 1 card, up to 95 t/s on 2 cards (Ti main, peer) |
| Kernel parity tests | green (one test has no binary) |
| Multi-GPU | peer and split; tensor is not built for this model |

## Benchmarks

![Single-stream decode](docs/img/bench-single.png)

![Serving throughput](docs/img/bench-serving.png)

More numbers (from `docs/ampere/BENCHMARKS_AND_USAGE.md`, measured with `basalt-bench -p 128 -t conv -r 3 --seed 1`):

| Scenario | Result |
|---|---|
| Single stream, 2 GPUs (Ti main, peer) | **90 +/- 4 t/s** decode, 66.6% draft acceptance |
| Single stream, no speculation | 48 t/s (~1.9x from speculative decoding) |
| Single GPU: RTX 3060 12 GB | 78 t/s |
| Single GPU: RTX 3060 Ti 8 GB | 67 t/s |
| Serving, 16 slots @ 8192 | ~240 t/s aggregate (62.7 t/s end-to-end wall) |
| Serving, 32 slots @ 4096 | ~253 t/s aggregate (88.6 t/s wall) |
| Context (1M-token request) | 238,080 cells fp16 KV, 527,616 int8, 947,200 q4_0 |

Important: decode speed swings with expert placement (hit rate was seen between 65.9% and 96.6%, moving decode between 65 and 84 t/s on the same two cards). Read every decode number together with its hit rate (`--decode-timing`).

### Qwen3.8-Flash-Next (IQ3_S, 86.8 GB - the streaming case)

The second validated pack. It is larger than the machine's RAM, so the coldest experts stay in the file and stream during decode - this is the streaming case, not the Qwen4 one. `basalt-bench -p 128 -t conv -r 3 --seed 1`:

| Mode | pp128 (t/s) | conv decode (t/s) |
|---|---:|---:|
| 1 card - RTX 3060 12 GB | 110 +/- 3 | 34 +/- 0 |
| 1 card - RTX 3060 Ti 8 GB | 80 +/- 2 | 29 +/- 0 |
| 2 cards - 3060 main, peer | **115 +/- 4** | **38 +/- 0** |
| 2 cards - 3060 main, split | 77 +/- 2 | 34 +/- 0 |
| 2 cards - Ti main, peer | 99 +/- 3 | 37 +/- 0 |
| 2 cards - Ti main, split | 78 +/- 3 | 34 +/- 0 |
| 2 cards - tensor | refused ("not built") | - |

Best on this box for Qwen3.8: `peer` with the 3060 as the main card. The 2-card gain is small next to Qwen4 because the expert feed saturates the PCIe/SSD path whatever the batch size.

### Strata vs Basalt - same pack over HTTP (Qwen3.8-Flash-Next IQ3_S)

A/B on the same box (RTX 3060 12 GB + RTX 3060 Ti 8 GB, 62 GiB RAM), same pack, same 8K context, both served through their OpenAI-compatible HTTP APIs. Harness: streaming chat completion, ~400-token prompt, `max_tokens=400`, 5 runs at 8K and 3 runs at 256K; medians below:

| Engine | Context ceiling | Decode (median) | TTFT (median) | First-request TTFT |
|---|---:|---:|---:|---:|
| Strata | 8K | **45.8 t/s** | 0.18 s | 3.41 s |
| Basalt | 8K | 37.3 t/s | 0.31 s | 3.50 s |
| Strata | 256K | 35.3 t/s | 0.22 s | 3.45 s |

At the same 8K context, Strata decodes about 23% faster than Basalt (45.8 vs 37.3 t/s), with a similar TTFT after warmup. The 256K row is the same server with a 256K context ceiling (the test prompt itself is short): raising the ceiling costs about 23% of decode speed (45.8 -> 35.3 t/s). Basalt decode varies with expert residency - a 3-run sample gave a 25.6 t/s median, the 5-run sample 37.3 t/s - so read it with that spread in mind. Both engines used both cards (Strata: Ti main, 3060 helper; Basalt: peer, 3060 main - the best mode for this pack in the matrix above).

### Concurrent agent-style requests (Qwen4-35B-A3B)

Each request is an OpenBot-style agent turn: a system prompt with the team rules, two function schemas (`get_market_price`, `read_journal`) and a short trading-data task, 300 max output tokens. Server: 2 slots.

| Concurrent requests | Output tokens | Wall | Aggregate |
|---:|---:|---:|---:|
| 2 | 410 | 8.5 s | **48.5 t/s** |
| 4 | 746 | 20.3 s | 36.7 t/s |
| 5 | 1010 | 24.3 s | 41.6 t/s |

Two requests are the sweet spot: both run in parallel, everything else queues. Tool calls were emitted by every response in these runs.

The same 2-request test on a single card (8K context):

| Configuration | Wall | Aggregate |
|---|---:|---:|
| 2 GPUs (split, 64K) | 8.5 s | **48.5 t/s** |
| RTX 3060 12 GB alone | 37.7 s | 10.9 t/s |
| RTX 3060 Ti 8 GB alone | 35.8 s | 11.5 t/s |

## Build on Ampere

### Bazzite

Bazzite's image-based host does not need a system-wide CUDA toolkit to run this fork. The installer uses a dedicated
Ubuntu 24.04 Distrobox, leaving the host's NVIDIA driver in place. Inside it, the installer sets up CUDA 13.5, the
compiler and Python dependencies, then builds `qwen4exp` for sm_86. It does not use the all-model build, which
includes kernels requiring newer GPUs.

On Bazzite x86-64, install the NVIDIA driver, Podman and Distrobox first; GPU 0 must be an RTX 30-series card.
Then run:

```bash
git clone https://github.com/brianberneker/basalt-ampere-bazzite.git
cd basalt-ampere-bazzite
bash install-bazzite.sh
```

The installer asks for an existing Qwen4-35B-A3B `.basalt` pack or permission to download the 34.4 GB pack,
which it verifies against the published SHA-256. Use `--model /path/to/model.basalt` to select an existing
pack or `--download` to approve the download up front. It stores the build and config in
`~/.local/share/basalt-bazzite` and prints the command to start the server:

```bash
distrobox enter basalt-bazzite -- "$HOME/.local/share/basalt-bazzite/bin/basalt" serve \
  --config "$HOME/.local/share/basalt-bazzite/basalt_config.json"
```

The API listens on `http://127.0.0.1:8080`. Stop other GPU-intensive model workloads before starting it.
Rerunning the installer with the same model reuses its container and build; it refuses to overwrite a different config.

**Why the cache limit:** on the tested 24 GB RTX 3090, automatic placement kept all experts in VRAM and selected a
TMA kernel that traps on Ampere. The generated config sets `expert-cache` to 8192 on 24 GB cards, leaving some
experts in RAM and avoiding that path. Smaller cards use automatic placement. This is a workaround, not a kernel fix.
The installer and real Qwen4 inference have been tested on Bazzite with an RTX 3090; other Bazzite hardware has
not yet been validated.

### Manual build

```bash
cd basalt
cmake -S . -B build-sm86 -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_CUDA_ARCHITECTURES=86 -DBASALT_MODELS=qwen4exp
cmake --build build-sm86 -j 3 --target basalt
```

Select sm_86 explicitly: the default targets Blackwell. `qwen4exp` builds the two model families validated on Ampere;
the all-model build includes kernels that require newer GPUs. The CUDA toolkit is found through `CUDA_HOME`/`nvcc`.
Details: [`docs/building.md`](docs/building.md).

## Run

```bash
export LD_LIBRARY_PATH=/usr/local/cuda-13.5/lib64

# benchmark (standard decode fixture, 3 repetitions, fixed seed)
./bin/basalt-bench --model models/Qwen4-35B-A3B-NVFP4.basalt -p 128 -t conv -r 3 --seed 1 \
  -- --gpu 1,0 --gpu-mode peer

# server (OpenAI-compatible API on port 8391)
CUDA_VISIBLE_DEVICES=0,1 ./bin/basalt serve --model models/Qwen4-35B-A3B-NVFP4.basalt \
  --gpu 1,0 --gpu-mode split --max-context 8192 --max-running 16 \
  --host 127.0.0.1 --port 8391
```

The `--gpu-mode` choice matters: **peer** is fastest for one stream, **split** when several requests run at once. `--max-running` is the slot count.

## Using the API

The server speaks the OpenAI API (and an Anthropic-style endpoint) with no API key by default. The model id is what `/v1/models` reports:

```bash
curl -s http://127.0.0.1:8391/v1/models

curl -s http://127.0.0.1:8391/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{"model":"Qwen4-35B-A3B","messages":[{"role":"user","content":"Explain a B-tree."}],
       "max_tokens":256,"temperature":0.6}'
```

With the OpenAI Python client:

```python
from openai import OpenAI
c = OpenAI(base_url="http://127.0.0.1:8391/v1", api_key="none")
r = c.chat.completions.create(model="Qwen4-35B-A3B",
                             messages=[{"role": "user", "content": "Explain a B-tree."}])
print(r.choices[0].message.content)
```

From another machine: start the server with `--host 0.0.0.0` and use `http://<server-ip>:8391/v1` as the base URL.

## What the port changed

27 files, +1270/-74 lines; kernel arithmetic stays bit-identical to the reference wherever the hardware allows:

- **`hc_fp8_mix.cu`**: the file-wide sm_90 guard is gone, a cp.async ring replaces TMA, staging-side swizzle, occupancy bound - decode +10%.
- **`common.cuh`**: `mma_fp8_e4m3` emulated below sm_120 with two BF16 MMAs; PDL compiled out below sm_90.
- **`hc_fused.cu`**: `ldmatrix` fix, weight row origin, scale copy, barrier, compute-capability gate - enabled on sm_86 with `BASALT_HC_AMPERE=1`.
- **`moe_fp4.cu`**: TMA ring replaced by a cp.async ring with a shared flag - bit-exact parity and ~10% faster (`BASALT_MOE_TMA=1` selects the old path).
- **`gdn_window.cu`**: the split path wrote through a null pointer on Ampere; a static scratch fixes it.
- **`fused_gr.cu`**: window FP8 dispatch for A3B; weights read once per tile instead of once per token.
- **`record_layer.cpp`**: verify side branches fork only on sm_90+ (removes an intermittent Ampere deadlock) and the join event is recorded.
- Support: `narrow_bf16.cuh`, `pdl.hpp`, `cmake/target_arch.cmake` (adds sm_86).

Full description of every change: [`docs/ampere/README.md`](docs/ampere/README.md).

## Verified kernel tests

| Test | Result |
|---|---|
| `hc_fp8_mix_parity` | 0 mismatched window/token |
| `hc8_parity` | ok |
| `hc_fused_parity` | 0 differing window sizes, 0 stuck reads |
| `narrow_bf16_parity` | OK (0 failures) |
| `prefill_hc_up_mix_test` | PASSED |
| `prefill_fp4_test` | ran, printed its bench |
| `fp8_parity` | not run: no binary in `build-sm86` |

## Known limitations

- FP8 MMA is emulated below sm_120 (two BF16 MMAs): the last bits can differ from an sm_90 build.
- The verify side branches are off on Ampere (the deadlock fix above).
- VRAM is tight: 511 MiB stayed free with the serve path warm.
- Decode speed swings with expert placement (read it with the hit rate).
- The CPU expert pool is the next limit; combine waits for the CPU tier's rows.
- `--gpu-mode tensor` is refused for this model ("not built").
- The sm_120-only paths (native FP8 MMA, TMA, PDL) are not exercised on this box.

## Documentation

- [`docs/ampere/README.md`](docs/ampere/README.md) - the full port report: tests, changes, multi-GPU playbook
- [`docs/ampere/BENCHMARKS_AND_USAGE.md`](docs/ampere/BENCHMARKS_AND_USAGE.md) - benchmarks, knob table, context capacity, API connection
- [`README.upstream.md`](README.upstream.md) - the upstream Basalt project page
- [`docs/`](docs) - the complete engine, configuration and model docs

## Credits and license

This work is based on [Basalt](https://github.com/jesdga95/basalt) by Jesús Gulfo, MIT licensed - the [`LICENSE`](LICENSE) file is kept. The Ampere port changes are documented in this repository.

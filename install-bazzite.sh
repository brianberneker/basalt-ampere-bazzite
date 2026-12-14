#!/usr/bin/env bash
set -Eeuo pipefail

usage() {
    cat <<'EOF'
Usage: bash install-bazzite.sh [--model PATH | --download]

Install the Qwen4 Ampere build in a dedicated Bazzite Distrobox.
Without an option, choose an existing .basalt model or approve the download.
EOF
}

fail() { printf 'Error: %s\n' "$*" >&2; exit 1; }
trap 'printf "Installation failed at line %s.\n" "$LINENO" >&2' ERR

choice=
model=
while (($#)); do
    case "$1" in
        --help|-h) usage; exit 0 ;;
        --model)
            [[ -z $choice && $# -ge 2 && -n $2 ]] || fail '--model needs one path and cannot be combined with --download'
            choice=existing
            model=$2
            shift 2 ;;
        --download)
            [[ -z $choice ]] || fail '--download cannot be combined with another model option'
            choice=download
            shift ;;
        *) fail "unknown option: $1" ;;
    esac
done

for cmd in podman distrobox nvidia-smi curl sha256sum tar python3 realpath; do
    command -v "$cmd" >/dev/null || fail "required command not found: $cmd"
done
[[ $(uname -m) == x86_64 ]] || fail 'only x86-64 is supported'
grep -q '^ID=bazzite$' /etc/os-release || fail 'this installer is for Bazzite'
podman info >/dev/null || fail 'rootless Podman is not available'

gpu=$(nvidia-smi --id=0 --query-gpu=name,compute_cap,memory.total --format=csv,noheader,nounits) ||
    fail 'NVIDIA GPU 0 is not available'
IFS=, read -r gpu_name gpu_cc gpu_mib <<<"$gpu"
gpu_cc=${gpu_cc//[[:space:]]/}
gpu_mib=${gpu_mib//[[:space:]]/}
[[ $gpu_name =~ GeForce[[:space:]]RTX[[:space:]]30[0-9][0-9] && $gpu_cc == 8.6 && $gpu_mib =~ ^[0-9]+$ ]] ||
    fail "GPU 0 is not a supported RTX 30-series sm_86 GPU: $gpu"

src=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
install_dir="$HOME/.local/share/basalt-bazzite"
box=basalt-bazzite
model_name=Qwen4-35B-A3B-NVFP4.basalt
model_sha=09bc931b1a7b8e2544fcc2b9d8c567f72e778fd4b4cbad0d7c21f7a74e3d07c0
model_url="https://huggingface.co/jesdga/Qwen4-35B-A3B-Basalt/resolve/main/$model_name"

if [[ -z $choice ]]; then
    printf 'Enter a path to an existing Qwen4-35B-A3B .basalt pack,\n'
    printf 'or press Enter to download the 34.4 GB official pack: '
    IFS= read -r model || fail 'no model selection provided'
    if [[ -n $model ]]; then choice=existing; else choice=download; fi
fi

if [[ $choice == existing ]]; then
    model=$(realpath -e -- "$model") || fail 'model path does not exist'
    [[ -f $model && -r $model ]] || fail 'model must be a readable regular file'
fi

if [[ -e $install_dir && ! -f $install_dir/.basalt-bazzite-install ]]; then
    fail "$install_dir already exists and is not an installer-owned directory"
fi
mkdir -p "$install_dir"
touch "$install_dir/.basalt-bazzite-install"

if [[ $choice == download ]]; then
    mkdir -p "$install_dir/models"
    model="$install_dir/models/$model_name"
    if [[ ! -e $model ]]; then
        available_kib=$(df -Pk "$install_dir" | awk 'NR == 2 {print $4}')
        [[ $available_kib =~ ^[0-9]+$ && $available_kib -ge 36000000 ]] ||
            fail 'the model download needs at least 36 GB of free space'
        curl --fail --location --retry 3 --continue-at - \
            --output "$model.part" "$model_url"
        printf '%s  %s\n' "$model_sha" "$model.part" | sha256sum --check ||
            fail "download checksum failed; inspect $model.part before retrying"
        mv -n -- "$model.part" "$model"
    fi
    printf '%s  %s\n' "$model_sha" "$model" | sha256sum --check ||
        fail "existing downloaded model has the wrong checksum: $model"
fi

python3 - "$src" "$model" <<'PY'
import json
import sys

sys.path.insert(0, sys.argv[1] + "/tools")
from model_file import ModelFile

model = ModelFile(sys.argv[2])
meta = json.loads(model.read("meta"))
if meta.get("name") != "Qwen4-35B-A3B" or (meta.get("gguf_kv") or {}).get("general.architecture") != "qwen4exp":
    raise SystemExit("Error: the selected pack is not Qwen4-35B-A3B")
PY

config="$install_dir/basalt_config.json"
python3 - "$config" "$model" "$gpu_mib" <<'PY'
import json
import os
import sys

path, model, memory = sys.argv[1], sys.argv[2], int(sys.argv[3])
entry = {"model": model}
if memory >= 22000:
    entry["expert-cache"] = 8192
config = {"version": 2, "models": [entry], "server": {"host": "127.0.0.1", "port": 8080}}
try:
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
except FileExistsError:
    with open(path, encoding="utf-8") as f:
        if json.load(f) != config:
            raise SystemExit(f"Error: {path} already contains different settings; preserve or edit it before retrying")
else:
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(config, f, indent=2)
        f.write("\n")
PY

if podman container exists "$box"; then
    label=$(podman inspect --format '{{ index .Config.Labels "io.basalt.bazzite-installer" }}' "$box")
    [[ $label == 1 ]] || fail "container $box already exists and was not created by this installer"
else
    distrobox create --yes --name "$box" --image docker.io/library/ubuntu:24.04 --nvidia \
        --additional-flags '--label=io.basalt.bazzite-installer=1'
fi
distrobox enter --no-tty "$box" -- /usr/bin/true
podman exec --user "$(id -u):$(id -g)" "$box" /usr/bin/test -r "$model" ||
    fail "the container cannot read $model"
podman exec --user "$(id -u):$(id -g)" "$box" /usr/bin/nvidia-smi \
    --id=0 --query-gpu=compute_cap --format=csv,noheader | grep -qx '8.6' ||
    fail 'the container cannot access the Ampere GPU'

keyring="$install_dir/cuda-keyring_1.1-1_all.deb"
curl --fail --location --retry 3 --output "$keyring" \
    https://developer.download.nvidia.com/compute/cuda/repos/ubuntu2404/x86_64/cuda-keyring_1.1-1_all.deb
podman exec --user 0:0 "$box" /usr/bin/dpkg -i "$keyring"
rm -- "$keyring"
podman exec --user 0:0 "$box" /usr/bin/apt-get update
podman exec --user 0:0 --env DEBIAN_FRONTEND=noninteractive "$box" /usr/bin/apt-get install -y --no-install-recommends \
    build-essential cmake ninja-build python3-venv cuda-compiler-13-5 cuda-cudart-dev-13-5 libcublas-dev-13-5 cuda-nvtx-13-5

tar -C "$src" --exclude='__pycache__' -cf - CMakeLists.txt cmake src include serve tools data assets \
    requirements.txt LICENSE THIRD_PARTY_LICENSES | tar -C "$install_dir" -xf -
user="$(id -u):$(id -g)"
podman exec --user "$user" --workdir "$install_dir" "$box" /usr/bin/python3 -m venv .venv
podman exec --user "$user" --workdir "$install_dir" "$box" .venv/bin/python -m pip install -r requirements.txt
podman exec --user "$user" --workdir "$install_dir" "$box" .venv/bin/python -m pip check
podman exec --user "$user" --workdir "$install_dir" "$box" /usr/bin/cmake -S . -B build-sm86 -G Ninja \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_CUDA_ARCHITECTURES=86 \
    -DCMAKE_CUDA_COMPILER=/usr/local/cuda-13.5/bin/nvcc -DBASALT_MODELS=qwen4exp
podman exec --user "$user" --workdir "$install_dir" "$box" /usr/bin/cmake --build build-sm86 -j 3 --target basalt
podman exec --user "$user" --workdir "$install_dir" "$box" bin/basalt --version
podman exec --user "$user" --workdir "$install_dir" "$box" bin/basalt --gpu-plan

printf '\nInstallation complete. Start Basalt with:\n'
printf 'distrobox enter %q -- %q serve --config %q\n' "$box" "$install_dir/bin/basalt" "$config"
printf 'The server listens on http://127.0.0.1:8080. Free the GPU from other model workloads before starting.\n'

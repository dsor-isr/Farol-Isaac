# Server setups

> **On the ISR HPC cluster the GPUs are only reachable through SLURM.** Skip this page and use [Running on the DSOR HPC cluster (SLURM)](05-DSOR-HPC-SLURM.md), with ready-to-submit scripts in [`slurm/`](../../slurm/). The setups below are for machines you control directly.

Copy-paste setups for machines you administer. All of them need an NVIDIA GPU with a recent driver.

```mermaid
flowchart LR
    subgraph A["A. Shared lab server"]
        a1["Apptainer SIF in /scratch"] --> a2["tools/farol.sh"] --> a3["WebRTC to laptop"]
    end
    subgraph B["B. Single workstation"]
        b1["Apptainer SIF"] --> b2["tools/farol.sh with local display"]
    end
    subgraph C["C. Docker host"]
        c1["docker run --gpus all"] --> c2["--network host for ROS 2"]
    end
```

## A. Shared server with streaming (Apptainer, no scheduler)

### One-time setup

```bash
# Ubuntu 24.04 packages
sudo apt-get update && sudo apt-get install -y git python3 software-properties-common
sudo add-apt-repository -y ppa:apptainer/ppa
sudo apt-get install -y apptainer

# the scripts expect a /scratch mount
sudo mkdir -p /scratch && sudo chmod 1777 /scratch
mountpoint /scratch || echo "WARNING: /scratch is not a separate mount; the scripts only require that it IS a mountpoint, see Troubleshooting"

git clone --recurse-submodules git@github.com:dsor-isr/Farol-Isaac.git
cd Farol-Isaac
tools/build_sif.sh
```

### Every session

```bash
cd Farol-Isaac
export FAROL_PUBLIC_IP=$(hostname -I | awk '{print $1}')   # or your public name or VPN address
tools/farol.sh launch --livestream sample_scenarios/wavy_medusa.json
```

### Firewall

Each user needs their own pair, `49100 + (UID mod 1000)` TCP and `47998 + (UID mod 1000)` UDP. To open the whole range for a lab:

```bash
sudo ufw allow 49100:50099/tcp
sudo ufw allow 47998:48997/udp
```

### Several users, several GPUs

Ports are already per-user. Pick a GPU per user with:

```bash
CUDA_VISIBLE_DEVICES=1 tools/farol.sh launch --headless sample_scenarios/calm_medusa.json
```

## B. Workstation with a display

No streaming needed: omit both flags and Isaac Sim opens a window.

```bash
tools/farol.sh launch sample_scenarios/wavy_medusa.json
```

## C. Docker without Apptainer

```bash
# NVIDIA Container Toolkit, once
curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey | sudo gpg --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg
curl -s -L https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list \
  | sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#' \
  | sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list
sudo apt-get update && sudo apt-get install -y nvidia-container-toolkit
sudo nvidia-ctk runtime configure --runtime=docker && sudo systemctl restart docker

# build
git clone --recurse-submodules git@github.com:dsor-isr/Farol-Isaac.git
cd Farol-Isaac
docker build -f docker/Dockerfile -t farol-isaac .

# run headless; --network host lets host ROS 2 nodes see the topics
docker run --rm -it --gpus all --network host \
  -v "$PWD/sample_scenarios:/scenarios" \
  farol-isaac launch --headless /scenarios/calm_medusa.json
```

Docker mode does not use `common.sh`, so there is no per-user port logic or scratch cache. To keep shader caches between runs add `-v farol-cache:/home/isaac-sim/.cache/farol-isaac` and `-e FAROL_DATA_DIR=/home/isaac-sim/.cache/farol-isaac`. Streaming from Docker needs the livestream Kit settings, pass them with `-e FAROL_KIT_ARGS="--/exts/omni.kit.livestream.app/primaryStream/publicIp=<ip> --/exts/omni.kit.livestream.app/primaryStream/signalPort=49100 --/exts/omni.kit.livestream.app/primaryStream/streamPort=47998"` and `launch --livestream`.

## D. Long runs in the background (machines without a scheduler)

```bash
tmux new -s farol
tools/farol.sh launch --headless sample_scenarios/wavy_medusa.json 2>&1 | tee ~/farol-$(date +%F-%H%M).log
# detach with Ctrl+b d, reattach with: tmux attach -t farol
```

On a SLURM cluster use the scripts in [`slurm/`](../../slurm/) instead.

## E. Updating

```bash
cd Farol-Isaac
git pull
git submodule update --init --recursive
tools/build_sif.sh        # keeps the old SIF as farol-isaac.sif.prev
```

# Farol Isaac: the farol CLI plus the dsor extensions, on top of NVIDIA Isaac Sim.
#
# Every step runs as the image's unprivileged isaac-sim user, and nothing at
# runtime needs to write inside the image, so it runs under Apptainer as any user.
#
# Build from the repository root (submodules must be checked out):
#   git submodule update --init --recursive
#   docker build -f docker/Dockerfile -t farol-isaac .
#
# Apptainer:
#   apptainer build farol-isaac.sif docker-daemon://farol-isaac:latest
#   apptainer run --nv farol-isaac.sif launch --headless scenario.json
#
# Docker (needs the NVIDIA Container Toolkit):
#   docker run --rm -it --gpus all --network host \
#     -v "$PWD/scenarios:/scenarios" farol-isaac launch --headless /scenarios/scenario.json

ARG ISAAC_SIM_VERSION=6.2.0

# farol2's custom messages (farol2_interfaces), built against ROS 2 Jazzy on
# Ubuntu 24.04 / Python 3.12: the same ABI as the Jazzy libraries bundled with
# Isaac Sim, which provide everything they depend on at runtime.
FROM ros:jazzy-ros-base AS ros_overlay
COPY modules/farol2/farol2_interfaces /ws/src/farol2_interfaces
RUN . /opt/ros/jazzy/setup.sh \
 && cd /ws \
 && colcon build --merge-install --packages-select farol2_interfaces --cmake-args -DBUILD_TESTING=OFF

FROM nvcr.io/nvidia/isaac-sim:${ISAAC_SIM_VERSION}

ENV ISAAC_SIM_ROOT=/isaac-sim \
    FAROL_ROOT=/opt/farol \
    ACCEPT_EULA=Y \
    PRIVACY_CONSENT=Y

# The base image ships /isaac-sim as 750, unreadable to Apptainer's calling user.
RUN chmod 755 ${ISAAC_SIM_ROOT}

COPY --chown=isaac-sim:isaac-sim modules/ ${FAROL_ROOT}/modules/
COPY --chown=isaac-sim:isaac-sim --chmod=755 docker/farol ${FAROL_ROOT}/bin/farol
COPY --from=ros_overlay --chown=isaac-sim:isaac-sim /ws/install ${FAROL_ROOT}/ros_overlay

# Install the CLI into Isaac Sim's own Python. --no-deps skips the isaacsim,
# usd-core and numpy wheels from pyproject.toml: the base image already ships
# Isaac Sim, pxr and numpy, and usd-core would shadow Kit's pxr.
# pyproj is dsor.isaac_sensors' GNSS geodesy (installed here: the image is read-only at runtime).
RUN ${ISAAC_SIM_ROOT}/python.sh -m pip install --no-cache-dir "click>=8.1" \
    -r ${FAROL_ROOT}/modules/isaac-sensors/requirements.txt \
 && ${ISAAC_SIM_ROOT}/python.sh -m pip install --no-cache-dir --no-deps -e ${FAROL_ROOT}/modules/farol-isaac-cli

# Gather every extension into one folder, passed to Kit by bin/farol. It lives
# in the image rather than in ~/.local/share/farol-extensions because Apptainer
# replaces $HOME with the host home.
RUN mkdir -p ${FAROL_ROOT}/extensions \
 && for ext in ${FAROL_ROOT}/modules/*/exts/*/ ${FAROL_ROOT}/modules/*/source/exts/*/; do \
        ln -sfn "${ext%/}" "${FAROL_ROOT}/extensions/$(basename "${ext}")"; \
    done

ENV PATH=${FAROL_ROOT}/bin:${PATH}
WORKDIR ${FAROL_ROOT}

ENTRYPOINT ["/opt/farol/bin/farol"]
CMD ["--help"]

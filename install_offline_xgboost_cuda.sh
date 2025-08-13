#!/usr/bin/env bash

# This script demonstrates how to download GPU‑enabled XGBoost (``py‑xgboost``)
# packages on a machine with internet access, then install them on an
# offline machine with an NVIDIA GPU.  It follows the workflow described
# in the assistant's instructions.  Run the online portion on a node
# that has network connectivity (not necessarily a GPU), copy the
# resulting ``local-conda`` directory to the target machine, then run
# the offline portion there.  Replace the CUDA version (``12.2``) with
# whatever your GPU driver supports.

set -euo pipefail

# Pick a CUDA version to advertise to the conda solver.  If the
# actual GPU has a different driver version, update this accordingly.
# By default we use 12.8 to align with the online installation example
# shown in the instructions.  Adjust this to match your GPU driver.
CUDA_VERSION="12.8"

# Name of the pre‑existing mamba environment to augment on the offline
# machine.  The offline installation phase will target this
# environment instead of creating a new one.  Modify this variable
# to match your environment name.
ENV_NAME="ch03_2025-07-17"

# Choose a working directory for downloads and local channel
DOWNLOAD_DIR="$HOME/pkgs_cuda_dl"
LOCAL_CHANNEL_DIR="$HOME/local-conda"

# Optional: path to an explicit specification file.  Generate this
# file on the online machine after successfully installing the GPU
# variant of XGBoost into your environment using:
#
#     conda list -n ${ENV_NAME} --explicit > xgb_spec.txt
#
# Copy ``xgb_spec.txt`` to the offline machine and set SPEC_FILE to
# point at it.  The offline phase will prefer installing from this
# file (using ``mamba install --file``), which bypasses the need for a
# channel index.  If the file does not exist, the script falls back
# to installing from the local channel.
SPEC_FILE="$HOME/xgb_spec.txt"

###############################################################################
# Online phase
#
# 1. Create a package cache and download the requested packages without
#    installing them.  The ``CONDA_OVERRIDE_CUDA`` environment variable
#    advertises a CUDA version so the solver is willing to select
#    builds that depend on the ``__cuda`` virtual package.
# 2. Convert the downloaded cache into a local channel and generate
#    ``repodata.json`` using ``conda index``.
###############################################################################

function online_phase() {
    echo "=== Online phase: downloading packages and preparing local channel ==="
    mkdir -p "${DOWNLOAD_DIR}"

    # Advertise CUDA to the solver so it can resolve GPU packages
    export CONDA_OVERRIDE_CUDA="${CUDA_VERSION}"
    # Set a private package cache so we don't pollute the global cache
    export CONDA_PKGS_DIRS="${DOWNLOAD_DIR}"

    # Use a throwaway environment name to trigger the solve.  The
    # ``--download-only`` flag fills the cache without creating the
    # environment.
    # Download the GPU build of py-xgboost.  We omit a Python
    # specification here because the target environment already
    # provides Python.  With ``--download-only`` we do not modify the
    # current environment; specifying no environment name avoids the
    # "Environment must first be created" error.  The packages will
    # still be placed in the cache defined by CONDA_PKGS_DIRS.
    mamba install -y -c conda-forge \
        "py-xgboost=*cuda*" \
        --download-only

    # Build a local channel.  Conda packages live under a platform
    # directory such as ``linux-64``; we copy all downloaded files
    # there and index them.
    mkdir -p "${LOCAL_CHANNEL_DIR}/linux-64" "${LOCAL_CHANNEL_DIR}/noarch"
    cp ${DOWNLOAD_DIR}/*.conda "${LOCAL_CHANNEL_DIR}/linux-64/" 2>/dev/null || true
    cp ${DOWNLOAD_DIR}/*.tar.bz2 "${LOCAL_CHANNEL_DIR}/linux-64/" 2>/dev/null || true
    # Generate repodata.json for the channel so conda can read it.
    conda index "${LOCAL_CHANNEL_DIR}"

    echo "Local channel prepared in ${LOCAL_CHANNEL_DIR}.  Copy this directory to the offline machine."
}

###############################################################################
# Offline phase
#
# After copying ``${LOCAL_CHANNEL_DIR}`` to the offline machine (for
# example via SCP), run this function on that machine.  It installs
# the desired packages from the local channel.  We set
# ``CONDA_OVERRIDE_CUDA`` again so the solver knows a GPU is present.
###############################################################################

function offline_phase() {
    echo "=== Offline phase: installing packages into existing environment ==="
    # Advertise CUDA again on the target machine so the solver
    # understands that a GPU is present and will accept GPU builds.
    export CONDA_OVERRIDE_CUDA="${CUDA_VERSION}"

    # If an explicit spec file exists, use it to perform the
    # installation.  This recreates the environment using exactly the
    # packages listed in the file, without requiring a channel index.
    # Be sure to copy the spec file generated on the online machine
    # (via ``conda list --explicit``) and the downloaded package
    # files into DOWNLOAD_DIR on the offline machine.  Set
    # CONDA_PKGS_DIRS so that conda/mamba can locate the packages.
    if [ -n "${SPEC_FILE}" ] && [ -f "${SPEC_FILE}" ]; then
        echo "Using explicit spec file ${SPEC_FILE} for installation."
        export CONDA_PKGS_DIRS="${DOWNLOAD_DIR}"
        mamba install -y -n "${ENV_NAME}" --offline --file "${SPEC_FILE}"
    else
        # Fall back to installing from the local channel.  This path
        # requires that ${LOCAL_CHANNEL_DIR} contains a valid
        # repodata.json (generated via ``conda index``).  We omit
        # ``python=...`` here so the solver does not attempt to
        # downgrade or upgrade Python.
        echo "Spec file not found; falling back to local channel installation."
        mamba install -y -n "${ENV_NAME}" -c "file://${LOCAL_CHANNEL_DIR}" --offline \
            "py-xgboost=*cuda*"
    fi
    echo "Installation complete; GPU‑enabled XGBoost has been installed into environment ${ENV_NAME}."
}

###############################################################################
# Entry point
#
# Pass ``online`` or ``offline`` as the first argument to run the
# corresponding phase.  Print usage if no argument is given.
###############################################################################

case "${1:-}" in
    online)
        online_phase
        ;;
    offline)
        offline_phase
        ;;
    *)
        echo "Usage: $0 {online|offline}"
        exit 1
        ;;
esac

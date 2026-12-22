# SPDX-License-Identifier: Apache-2.0
# Neno 0.2.2 has no native Windows program: on Windows it runs through WSL (Windows Subsystem for Linux).
#
#   1. Open PowerShell and run:  wsl --install -d Ubuntu     (once; restart if it asks)
#   2. Open Ubuntu and run:      curl -fsSL https://raw.githubusercontent.com/slm4apps/neno/main/install.sh | sh
#
# Use install.sh inside WSL; this script installs nothing.
Write-Host "neno: Neno 0.2.2 runs on Windows through WSL (Ubuntu). Install WSL with: wsl --install -d Ubuntu"
Write-Host "neno: then, inside Ubuntu, run: curl -fsSL https://raw.githubusercontent.com/slm4apps/neno/main/install.sh | sh"
exit 1

# Multi-Arch Publishing (`linux/amd64` + `linux/arm64`)

This image supports two native multi-arch publishing workflows (both avoid slow QEMU emulation).

## GitHub Actions Native CI (`.github/workflows/docker-publish.yml`)

The workflow builds `linux/amd64` natively on `ubuntu-24.04` and `linux/arm64` natively on `ubuntu-24.04-arm` in parallel, verifies each pushed digest natively with the C++26 example, linters, Valgrind, and a CMake/Ninja/mold smoke test, and merges both into a unified OCI manifest list on Docker Hub.

### One-Time Repository Setup

1. Ensure the repository is **Public** (for free GitHub-hosted `ubuntu-24.04-arm` runners) or has ARM64 runner billing enabled.
2. Add two repository secrets under **Settings → Secrets and variables → Actions**:
   - `DOCKERHUB_USERNAME` (e.g., `seerich`)
   - `DOCKERHUB_TOKEN` (Docker Hub Personal Access Token with Read/Write permissions)

### Triggering a Release

- **GitHub UI:** **Actions → Build & Publish Multi-Arch Docker Image → Run workflow** (optional `tag` input defaults to UTC `YYYYMMDD`, `push_latest` defaults to `true`).
- **GitHub CLI:**
  ```sh
  gh workflow run docker-publish.yml -f tag=20261204
  ```
- **Git tag push:**
  ```sh
  git tag v20261204 && git push origin v20261204
  ```

---

## Two-Machine Native Build + Manifest Merge

If you prefer building locally on your own `x86_64` and `arm64` machines:

1. On your **x86_64** machine:
   ```sh
   just docker-build
   just docker-test
   just docker-push-arch 20261204     # pushes seerich/cppdev:20261204-amd64
   ```
2. On your **ARM64** machine (e.g., Apple Silicon Mac or Linux ARM64 host):
   ```sh
   just docker-build
   just docker-test
   just docker-push-arch 20261204     # pushes seerich/cppdev:20261204-arm64
   ```
3. From **either** machine, merge both into a multi-arch manifest list:
   ```sh
   just docker-manifest 20261204      # publishes seerich/cppdev:20261204 and :latest
   ```

### Single-Arch or Direct Buildx Push

```sh
just docker-push 20261204                 # single-arch push: seerich/cppdev:20261204
just docker-build-multiarch 20261204      # direct multi-arch push (requires a multi-arch buildx builder)
```

### Verifying Published Manifests

```sh
docker buildx imagetools inspect seerich/cppdev:latest
```

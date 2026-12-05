# GitOps deployment with ArgoCD

```
push code ──► GitHub Actions ──► build + push images to ghcr.io
                    │
                    └─► commit new tags to gitops/kustomization.yaml
                                   │
              ArgoCD (in cluster) ◄┘ watches gitops/ on main and syncs
```

## Deploy (one command)

```bash
./deploy.sh          # uses your current kubectl context
./deploy.sh --kind   # or: create a local kind cluster first
```

This installs ArgoCD, registers `argocd/application.yaml`, and waits until the
app is Synced and Healthy. ArgoCD then owns everything in `gitops/`:
auto-sync, prune, and self-heal are on.

- Frontend: `http://<node-ip>:31000`, backend: `http://<node-ip>:31100`
- ArgoCD UI: `kubectl -n argocd port-forward svc/argocd-server 8080:443`,
  then https://localhost:8080 (the script prints the admin password)

Remove the app: `./deploy.sh --destroy`

## Before the first deploy on a real cluster

Set the addresses in `gitops/config.yaml` to your node's IP
(`VITE_API_PATH` is called from the browser, so it must be reachable from it),
then commit and push. The defaults (`localhost`) work for `--kind`.

## After the first CI run

The workflow pushes images to `ghcr.io/<owner>/wanderlust-{backend,frontend}`.
New GHCR packages are **private**: make both public (GitHub → Packages →
package settings → Change visibility) or the cluster can't pull them.

## Day-to-day

| You want to…              | Do this                                              |
|---------------------------|------------------------------------------------------|
| Ship a code change        | push to `main` under `backend/` or `frontend/`       |
| Change config or replicas | edit `gitops/*.yaml`, push                           |
| Roll back                 | `git revert` the `gitops: deploy …` commit, push     |
| See status                | `kubectl -n argocd get application wanderlust`       |

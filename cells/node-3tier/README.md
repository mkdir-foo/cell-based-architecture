# node-3tier

Cell `node-3tier` is the Node.js 3-tier application. Its components live in this directory.

```
web <=> api <=> db
```

`web/` and `api/` each have a `Dockerfile` and describe how to install and run that app.

Image builds target this cell only. `.github/scripts/build-images.sh` reads regular files at `cells/node-3tier/<component>/Dockerfile` and pushes `${registry}/node-3tier/<component>:<tag>` into that component's ECR repository. A `Dockerfile` anywhere else in the repo is not a build target.

`tests/run.mjs` is this cell's integration suite. It is not an image component. Run it with `node cells/node-3tier/tests/run.mjs`. `.github/workflows/tests.yml` runs that command, and Deploy calls that workflow before rollout.



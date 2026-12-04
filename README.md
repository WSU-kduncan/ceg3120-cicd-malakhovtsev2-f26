# CEG3120 - Project 6/7 - CI/CD
Course work for CEG 3120 at Wright State University, Department of Computer Science and Engineering

Repository contains static website containerized with Docker, its built and pushed to DockerHub automatically with Continuous Integration of GitHub Actions and deployed automatically to an AWS EC2 instance through webhook, which is Continuous Deployment part.

## Contents

| Path | Contents |
| ---- | -------- |
| [web-content](web-content) | Website's HTML and CSS | 
| [Dockerfile](Dockerfile) | Builds an `httpd:2.4` image that serves `web-content` |
| [.github/workflows/](.github/workflows/) | GitHub Actions workflow that builds and pushes the image on `v*.*.*` tags |
| [deployment](deployment/) | [refresh.sh](/deployment/refresh.sh) script, `webhook` definition in [hooks.json](deployment/hooks.json) and [webhook.service](deployment/webhook.service) systemd file |
| [images](images/) | screenshots used for documentation |
| [sample](sample/) | provided course markdown example |

## Documentation

- [README-CI.md](README-CI.md) - **Continuous Integration (Project 6)**: building the Docker image, GitHub Actions workflow, repository secrets, semantic versioning with git tags.
- [README-CD.md](README-CD.md) - **Continuous Deployment (Project 7)**: AWS EC2 Instance, container refresh script, `webhook` listener and service, GitHub webhook that deploys images automatically
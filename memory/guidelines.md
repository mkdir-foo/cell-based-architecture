---
name: guidelines
description: Toptal screening brief for candidate Sage. Task, requirements, deliverables, deadlines, and interview rules. Source of truth for what must be built.
metadata:
  type: project
paths:
  - "cells/node-3tier/README.md"
  - "cells/node-3tier/api/"
  - "cells/node-3tier/web/"
  - "cells/node-3tier/tests/run.mjs"
---

# Toptal Screening: Sample Project

Candidate: Sage. Present a client-ready sample project in a live 60-minute interview. Interviewer is a Toptal developer expert acting as a hypothetical client. Schedule the interview early, before starting work, because slots fill fast.

## Files

- `cells/node-3tier/README.md`: cell overview, `web <=> api <=> db`, and the image-build boundary.
- `cells/node-3tier/api/`, `cells/node-3tier/web/`: upstream Node app, base for the system. See [[app-bugs]].
- `cells/node-3tier/tests/run.mjs`: integration suite for that cell. See [[app-bugs]].
- `memory/architecture.md`: stack decisions made against this brief. See [[architecture]].
- `memory/environment.md`: dev container, git remotes, CI. See [[environment]].

## Task

Design a continuous delivery architecture for a scalable and secure 3-tier Node application.

- Application: <https://git.toptal.com/henrique/node-3tier-app2>. Fork or clone it as the base.
- Web and API tiers are exposed to the Internet.
- DB tier is **not** accessible from the Internet.
- Function matters more than custom UI. Pay attention to details and good development practices.
- Assessed on: project infrastructure, basic problem-solving, effective use of preferred frameworks and libraries.

## Requirements

- [8/10] Create resources for all tiers.
- [9/10] Provision the whole architecture via an infrastructure-as-code tool.
- [7/10] Handle server (instance) failures.
- [8/10] Update components without downtime.
- [7/10] Fully automate deployment of new code.
- [9/10] Back up the database and any mutable storage at least daily.
- [8/10] Make all relevant logs for all tiers easily accessible. Logs on hosts do not count.
- [10/10] Deploy on one major cloud: AWS, Google Cloud, Azure, DigitalOcean, or RackSpace.
- [9/10] Present historical metrics to spot and debug bottlenecks.
- [2/10] Implement a CDN for content distribution by client location.

## Deliverables

Commit all of these to the Toptal git repo:

1. Architecture diagram or PPT to explain the design in the interview.
2. Configuration scripts (Terraform, Ansible, CloudFormation, or ARM templates).
3. Runtime handling scripts (start, stop, scale nodes).
4. Backup scripts.
5. Full test suite (do not write tests until this stage).

Another git provider may be used for hooks, CI/CD, or features Toptal git lacks. The CI/CD pipeline code must still be pushed to Toptal git. The complete solution must be deployed and working before the interview.


## Interview

- Format: 40 minutes presenting and answering client questions, 20 minutes feedback and next steps.
- Expect to make changes or improvements on the fly, alone. Be ready to walk through code and explain decisions.
- Screen sharing is required, so join from a computer. Test camera, microphone, and screen sharing first. Join on time.

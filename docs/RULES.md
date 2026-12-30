# Project rules

- Everything of the project stays inside this folder: code, builds, worktrees, agent files.
- Agents work in `.worktrees/<branch>`, never in a folder next to the project.
- Build output goes to `build/` or `.build/`; it is not committed.
- Secrets live in `.env` files that are not committed.
- Every service has its own folder (`server/`, `web/`, `services/<name>/`); a new service is added
  as a new folder and listed in `docs/STRUCTURE.md`.
- Every command that must keep running for local work is listed in ashTerm's Services tab:
  `ashterm services add NAME "COMMAND" [--folder PATH] [--port N]`.
- The user interface is in English unless the project says otherwise.
- One finished feature is one commit; the version is raised by SemVer: fix → patch, feature → minor,
  breaking change → major.

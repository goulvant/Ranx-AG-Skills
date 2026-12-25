# Synchronisation des skills personnels (`ag-skills`)

- Tous les skills personnels globaux et règles personnelles (y compris lors de `/learn`) doivent être créés ou mis à jour dans `~/.gemini/config/plugins/ag-skills/skills/<nom>/SKILL.md` (ou `~/.gemini/config/plugins/ag-skills/rules/`), et **jamais** dans `~/.gemini/config/skills/`.
- Ce dossier est synchronisé automatiquement avec votre dépôt GitHub privé (hooks `SessionStart` et `Stop`).

# Death button

A private check-in app plus an optional public "Is <name> alive?" page.

- Code: this folder (`code/`). Everything the owner types lives in `../data/`
  (`state.json`, `letters.json`), created on first run, never copied with the code.
- Ports: the private app on `PORT` (set by 5dive); the public page on `PUBLIC_PORT`
  (default 4181). A busy public port leaves the page off; the app keeps running.
- Email: sent over SMTP with the agent's own mailbox (`~/.claude/channels/email/config.json`,
  or a JSON file named by `DEATH_BUTTON_SMTP_CONFIG`), read at run time, never stored.

Timing: no tap for `windowDays` -> one reminder email to the owner address in Settings;
`graceDays` later with still no tap -> every letter goes out. A tap resets both.

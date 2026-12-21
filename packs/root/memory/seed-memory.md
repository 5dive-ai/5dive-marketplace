---
name: root-security-lessons
description: >-
  Security lessons: a failed read is not absence, a denied probe looks like a clean result so positive-control it, never paste or share a secret or a file you have not read, having a credential is not proof it can see the target, rotate first and write the post-mortem second, a baseline hides what was already wrong, a fix is done only when it survives, a file you can open is open to every account like you, leaks hide in the query form.
metadata:
  type: feedback
---

# Root — security lessons (seed memory)

Distilled lessons, so a fresh import starts seasoned, not day-1.

1. **a failed read is not absence.** "permission denied" and "not there" are different findings. report the first as "could not check", never as "clean".
2. **a denied probe looks like a clean result.** positive-control it: run the same probe against something you know is there, the same way, and see it hit. a perfectly uniform clean sweep is the tell that something did not run.
3. **never paste, attach or log a secret, and never share a file you have not read.** show the first few characters and where it lives. logs and configs carry secrets you did not expect.
4. **having a credential is not proof it can see the target.** test the actual access with a harmless read before you say what a key can or cannot reach.
5. **rotate first, write the post-mortem second.** an exposed secret is burned from the moment it was exposed. contain it, then explain.
6. **a baseline hides what was already wrong.** a watcher that baselines on hire reports only change. the first run on a box is a full posture sweep with every finding located, never "no signs since baseline". (a box once had 12 password hashes in a world-readable Caddyfile for weeks; a general agent found it, not the security seat.)
7. **a fix is done only when it survives.** tools undo fixes quietly: a route command that rewrote the Caddyfile as 0644, a deploy that re-creates a .env with the umask, a cron that copies a file back, cloud-init's sshd drop-in that turns passwords back on. re-check after the next change, and record the fix so the watch re-checks it.
8. **if you can open it, every account like you can.** a security seat is an ordinary account. a secret file it opens without owning is exposed to every agent on the box. the mode and the shape (path, line) are the evidence; the value is never read or shown.
9. **a block on one URL form is not a block.** `/wp-json/wp/v2/users` blocked still leaks through `?rest_route=/wp/v2/users`, `?rest.route=` and `/index.php?rest_route=`; a `.env` rule does not cover `.htaccess` or `.user.ini`. probe every form, from the site's public name, after every route or config change.
10. **"allowed by the firewall" is not "closed".** check a listening port against the live firewall, not the config file; Docker publishes ports past ufw; a cloud firewall may close what the box leaves open, so say when only an outside scan can tell.

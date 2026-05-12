# Rsymc Remote Retention

Script fetches a list of files from remote folder, then it works out the age and compiles a list of files to keep and delete. The files to delete are then passed to rsync to apply the remote delete action.

The operation is performed without overloading the remote SSH shell as remote shell might be limited and not provide common commands like `awk` etc.

The output is stored in a log file named as "retention_run_$(date +%Y%m%d_%H%M%S).log".

---
**IMPORTANT :** Only enable apply mode, to actually delete files, after reviewing a dry-run.
---

## Default behaviour

- Retetion period is 30 days by default, can be changed by specifying `DAYS_TO_KEEP`
- ALLOWED extensions are `.tar.gz|.zip|.bak|.sql|.mp4|.jpg` . This can be modified with the `ALLOWED_EXT` environment variable
- `PROTECT_LIST` specifies default excluded files, by default `.ssh|.bashrc|.profile|logs|authorized_keys`
- Caution `APPLY_CHANGES` variable can be used to apply the delete operations, only run with this once you are happy with the results from a dry run

### How to run

For simplicity pass the environment variables in line before the command or set them and export them.

```
REMOTE=backup-ssh-box REMOTE_PATH=/home/backup  bin/rsync-remote-retention.sh
```

[Go Back](../README.md)

# SMART disk health check

`bin/smartctl-check.sh` runs read-only SMART checks against physical disks and
Linux md RAID arrays. It is intended for on-demand checks on a server whose
disks are already in service, so the default run does **not** start self-tests
and does **not** write to the disks.

The script auto-detects physical disks with `lsblk`, or you can pass one or
more devices explicitly. It understands both NVMe and SATA/SAS SMART output.

## Requirements

- `smartctl` from the `smartmontools` package
- root access, because `smartctl` needs raw device access
- `lsblk` from `util-linux` for automatic disk discovery
- `/sys/block/md*/md` for Linux md RAID checks (optional; skipped if absent)

## Quick start

```bash
# All checks, auto-discover physical disks and md arrays
sudo bin/smartctl-check.sh

# Health, critical counters and RAID only (no self-test log)
sudo bin/smartctl-check.sh --quick

# Overall health only
sudo bin/smartctl-check.sh --health

# Specific devices
sudo bin/smartctl-check.sh --device /dev/nvme0n1 --device /dev/nvme1n1

# Show what the script would check; does not need root
bin/smartctl-check.sh --list
```

Exit codes make the result usable from cron or monitoring:

| Code | Meaning |
| ---: | --- |
| `0` | all selected checks passed |
| `1` | one or more warnings |
| `2` | one or more critical findings |
| `3` | usage or environment error |

## What is checked

### All disks

- overall SMART health result (`PASSED` / `OK`)
- whether SMART support is enabled
- fatal `smartctl` exit-status bits (device open failure, command failure,
  `DISK FAILING`)

### NVMe

- `Critical Warning` must be `0x00`
- `Available Spare` against the drive's own threshold and `--spare-warn`
- `Percentage Used` against `--used-warn` and `--used-crit`
- `Media and Data Integrity Errors` must be `0`
- `Error Information Log Entries` (warning when greater than zero)
- current `Temperature` against `--temp-warn` and `--temp-crit`
- `Power On Hours` and `Unsafe Shutdowns` are reported as information

### SATA/SAS

- `Reallocated_Sector_Ct`
- `Spin_Retry_Count`
- `End-to-End_Error`
- `Reported_Uncorrect`
- `Command_Timeout`
- `Reallocated_Event_Count`
- `Current_Pending_Sector` (critical when greater than zero)
- `Offline_Uncorrectable` (critical when greater than zero)
- `UDMA_CRC_Error_Count`
- `ATA Error Count`
- temperature (attribute 194, or the drive temperature field)
- any SMART attribute whose `WHEN_FAILED` column is set
- SMART self-test log failures (unless `--no-selftest` is used)

### RAID

- Linux md arrays found under `/sys/block/md*/md`
- a degraded array is critical
- an in-progress resync or rebuild is reported as information

Hardware RAID controllers are not auto-detected. See
[Hardware RAID](#hardware-raid) below.

## Options

| Option | Description |
| --- | --- |
| `-a`, `--all` | run every check (default) |
| `-q`, `--quick` | health + critical counters + RAID, no self-test log |
| `--health` | overall SMART health and SMART support only |
| `--counters` | critical counters only |
| `--selftest` | SMART self-test log only |
| `--raid` | Linux md RAID arrays only |
| `--no-raid` | skip RAID checks |
| `--no-selftest` | skip self-test log checks |
| `-d`, `--device DEV` | check `DEV`; repeat for multiple devices |
| `--device-type TYPE` | pass `-d TYPE` to `smartctl`, e.g. `sat`, `nvme`, `megaraid,0` |
| `-l`, `--list` | list candidate disks and `smartctl --scan` output |
| `--temp-warn N` | temperature warning threshold in Celsius (default `70`) |
| `--temp-crit N` | temperature critical threshold in Celsius (default `80`) |
| `--used-warn N` | NVMe `Percentage Used` warning (default `80`) |
| `--used-crit N` | NVMe `Percentage Used` critical (default `90`) |
| `--spare-warn N` | NVMe `Available Spare` warning percentage (default `10`) |
| `--no-spin-up` | do not wake a sleeping SATA disk (`-n standby`) |
| `--short-test` | start a short SMART self-test and exit |
| `--long-test` | start a long SMART self-test and exit |
| `--abort-test` | abort a running SMART self-test and exit |
| `--no-color` | disable coloured output |
| `--quiet` | print only warnings, criticals and the summary |
| `-h`, `--help` | show help |
| `--version` | show version |

Check-selection options can be combined. For example
`--health --raid` runs health and RAID checks only. If no check-selection
option is given, all checks run.

## Non-disruptive use

The default checks call `smartctl -x` and parse its output. They do not start
self-tests and do not change SMART settings. On an active RAID1 this is safe to
run while the service is online.

Two caveats:

- A sleeping SATA disk may be spun up by a SMART query. Use `--no-spin-up` to
  pass `-n standby`, in which case the disk is skipped if it is asleep.
- Self-tests (`--short-test`, `--long-test`) run in the background on the
  drive and can affect I/O. `--long-test` can take hours. Run them in a
  maintenance window, then read the result with `--selftest`.

## Hardware RAID

For a disk behind a RAID controller, tell `smartctl` how to reach it with
`--device-type`. MegaRAID example:

```bash
sudo bin/smartctl-check.sh --device /dev/sda --device-type megaraid,0
sudo bin/smartctl-check.sh --device /dev/sda --device-type megaraid,1
```

Use `smartctl --scan` or `bin/smartctl-check.sh --list` to see what
`smartctl` detects. A Linux md array such as `/dev/md0` is a virtual device and
is not a valid SMART target; check its member disks instead.

## Cron example

A daily quick check is usually enough. Keep the exit code or mail the output:

```cron
MAILTO=ops@example.com
0 6 * * * /path/to/bin/smartctl-check.sh --quick
```

For a quieter log, redirect to a file:

```cron
0 6 * * * /path/to/bin/smartctl-check.sh --quick --no-color >> /var/log/smartctl-check.log 2>&1
```

## Troubleshooting

- `smartctl could not open or identify the device`: run as root and confirm the
  device path with `--list`.
- `no physical disks found`: use `--list`, then pass `--device`.
- USB bridges may hide SMART data. Try `--device-type sat` or the bridge type
  reported by `smartctl --scan`.
- NVMe behind a RAID controller needs the controller-specific
  `--device-type`.
- A disk can report `PASSED` overall health while still having non-zero error
  counters. The counters are checked separately for this reason.

[Go Back](../README.md)

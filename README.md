# Bash Essentials
A repository for generic bash scripts to be included in other projectsas a generic distributable bare list of libraries.

**Important: ** Please read the [License](./LICENSE.md) before using and understand the rules and disclaimer conditions.

TODO: look into https://github.com/bpkg/bpkg

## [ArgParser](./docs/ARG_PARSER.md)
## [Move Rename](./docs/MOVE_RENAME.md)
## [Wait For Docker Compose](./docs/WAIT_FOR_DOCKER_COMPOSE.md)
## [Remote db file restore](./docs/REMOTE_DB_FILE_RESTORE.md)
## [Folder Backup](./docs/FOLDER_BACKUP.md)
## [Bash Docker](./docs/BASH_DOCKER.md)
## [Environment Replacement](./docs/ENV_REPLACE.md)
## [Optimise web images](./docs/OPTIMISE_FOR_WEB.md)
## [Detect and trash images without persons](./docs/DARKNET_DETECT_AND_TRASH.md)
## [Generate SSH key for Github using Docker](./docs/SSH_KEYGEN_GITHUB_DOCKER.md)
## [Rename Files with Specific Dates](./docs/FILE_WITH_DATES_RENAME.md)
## [Natwest bank statements naming script](./docs/NATWEST_STATEMENT_RENAME.md)
## [Simple Retention](./docs/SIMPLE_RETENTION.md)
## [Rsync Remote Retention](./docs/RSYNC_REMOTE_RETENTION.md)
## [SMART disk health check](./docs/SMARTCTL_CHECK.md)

## Docker Compose check for X amount of 0 exited processes
When running docker-compose up in detached mode the processes/containers might not be ready or might fail after sometime
from the up sequence.
This script checks 20 times with 2 seconds intervals, so up to approximately 40 seconds, how many docker containers
exited with a 0 exit code.

For instance if using composer and another script you would expect its container to exit
with code 0. As they are two containers you can call the script such as

`bin/docker-compose-exit-check.sh 2`

## Docker Compose sample command to register Gitlab runners to projects
It expects to be run on a docker host where the `gitlab-runner` is runnig from docker-compose.

`docker-compose-register-gitlab-runner.sh token1,token2`

# Selected Tables import/export
Can be used to import and export specific tables from a db. Example:

```
DB_USER=root  DB_PASS=qwerty  DB_NAME=wordpress  DB_HOST=127.0.0.1 DB_PORT=3307 FILE_PATH="fixtures/file.sql" bin/selected-tables-import-export.sh "wp_ad2kb8_sib_model_forms wp_ad2kb8_sib_model_users"
```

# Build Status

[![Build Status](https://travis-ci.com/bizmate/bash-essentials.svg?branch=master)](https://travis-ci.com/bizmate/bash-essentials)

# Move Rename
Moves files from an old folder to a new one making sure it does not
overwrite files with the same size and instead it adds a prefix
underscore to the new file when moved.

Aimed at moving log files to a new folder making sure no file is
overwritten

### Example call

```
$ bin/moverename.sh from=/home/bizmate/Documents/testFrom/ to=/home/bizmate/Documents/testTo pattern=app*
```

[Go Back](../README.md)

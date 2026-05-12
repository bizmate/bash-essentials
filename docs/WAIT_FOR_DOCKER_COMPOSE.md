# Move Rename
When using docker compose in detached mode it might take sometime before
the state of a container is ready to perform the full operations it is
required for. For instance apache takes sometime to start and be
available on a port, the same if you are doing some file packing in the
container when running a build, for instance `composer install`

### Example call

```
./bin/wait_for_docker.bash "ready to handle connections"
```

[Go Back](../README.md)

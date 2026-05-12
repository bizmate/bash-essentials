# Arg PArser

bin/arg-parser.sh is a generic argument parser. It has limitations as
it does not handle spaces, so remember it is based on word splitting.

### Example
To import it

```
CSDIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
#include arg parser - fetch args with function argValue
. "$CSDIR/arg-parser.sh"
```

and to get your params just add the following if you parameter name is `from`
`FROM=$(argValue from)`

[Go Back](../README.md)

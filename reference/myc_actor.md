# Who is acting

Every change records an actor. The default is the `mycelium.actor`
option, or the system user.

## Usage

``` r
myc_actor(actor = NULL)
```

## Arguments

- actor:

  `"human:<name>"` or `"agent:<name>"`.

## Value

The actor string.

## Examples

``` r
myc_actor("human:ana")
#> [1] "human:ana"
```

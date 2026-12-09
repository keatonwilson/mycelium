# What agents may do without review

Agent calls outside the policy become proposals for a person to decide.

## Usage

``` r
myc_policy(agent_apply = "annotate")

myc_set_policy(g, policy, actor = myc_actor())
```

## Arguments

- agent_apply:

  Curation verbs agents may apply directly.

- g:

  A
  [`myc_graph()`](https://keatonwilson.github.io/mycelium/reference/myc_graph.md).

- policy:

  A `myc_policy()`.

- actor:

  Must be human.

## Value

`myc_policy()` returns a policy; `myc_set_policy()` returns `g`
invisibly.

## Examples

``` r
myc_policy(agent_apply = c("annotate", "confirm"))
#> $agent_apply
#> [1] "annotate" "confirm" 
#> 
#> attr(,"class")
#> [1] "myc_policy"
```

# Define what the graph can contain

A schema lists the entity types and relations the graph may hold.
Extraction is restricted to it, and it is stored with the graph.

## Usage

``` r
myc_schema(entities, relations = list())

myc_relation(from, to, description = NULL, attributes = NULL, one_per = NULL)
```

## Arguments

- entities:

  Named list of
  [`ellmer::type_object()`](https://ellmer.tidyverse.org/reference/type_boolean.html).
  Each needs a `name` string.

- relations:

  Named list of `myc_relation()`.

- from, to:

  Entity type names the relation may start from and point to.

- description:

  What the relation means, shown to the model.

- attributes:

  Optional
  [`ellmer::type_object()`](https://ellmer.tidyverse.org/reference/type_boolean.html)
  of extra fields.

- one_per:

  `"from"` or `"to"` when the relation holds one value at a time for
  that end: `myc_relation("Person", "Company", one_per = "to")` says a
  company has one CEO at a time. A new value then closes the previous
  one, following the usual trust rules, without relying on the model to
  call them contradictory, and restating the same pair counts as the
  same fact. Two values starting the same day are both marked contested.
  `c("from", "to")` holds at both ends: a company has one CEO and a
  person is CEO of one company. `NULL` (the default) allows several at
  once.

## Value

A schema or relation object.

## Examples

``` r
myc_schema(
  entities = list(
    Client = ellmer::type_object(name = ellmer::type_string()),
    Study = ellmer::type_object(name = ellmer::type_string())
  ),
  relations = list(COMMISSIONED = myc_relation("Client", "Study"))
)
#> <mycelium::myc_schema>
#>  @ entities : List of 2
#>  .. $ Client: <ellmer::TypeObject>
#>  ..  ..@ description          : NULL
#>  ..  ..@ required             : logi TRUE
#>  ..  ..@ properties           : List of 1
#>  .. .. .. $ name: <ellmer::TypeBasic>
#>  .. .. ..  ..@ description: NULL
#>  .. .. ..  ..@ required   : logi TRUE
#>  .. .. ..  ..@ type       : chr "string"
#>  ..  ..@ additional_properties: logi FALSE
#>  .. $ Study : <ellmer::TypeObject>
#>  ..  ..@ description          : NULL
#>  ..  ..@ required             : logi TRUE
#>  ..  ..@ properties           : List of 1
#>  .. .. .. $ name: <ellmer::TypeBasic>
#>  .. .. ..  ..@ description: NULL
#>  .. .. ..  ..@ required   : logi TRUE
#>  .. .. ..  ..@ type       : chr "string"
#>  ..  ..@ additional_properties: logi FALSE
#>  @ relations: List of 1
#>  .. $ COMMISSIONED: <mycelium::myc_relation>
#>  ..  ..@ from       : chr "Client"
#>  ..  ..@ to         : chr "Study"
#>  ..  ..@ description: NULL
#>  ..  ..@ attributes : NULL
#>  ..  ..@ one_per    : NULL
```

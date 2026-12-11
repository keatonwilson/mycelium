# Schema for the AMI meeting set, using only what mycelium has today: no stance or speaker
# fields, so proposals and decisions both land as facts. Sourced by run.R.
# No TARGETS relation (remote -> user group): a sixth relation makes the extraction schema
# too large for the API ("compiled grammar is too large"), and every call fails.
schema <- myc_schema(
  entities = list(
    Remote = ellmer::type_object(
      name = ellmer::type_string("The team's colour followed by 'remote', such as 'Red remote'"),
      selling_price = ellmer::type_string("Planned selling price, with currency"),
      max_production_cost = ellmer::type_string("Most the remote may cost to produce, with currency")),
    Person = ellmer::type_object(name = ellmer::type_string(
      "The speaker label the transcript uses, such as 'Red Project Manager'; never a first name alone")),
    Feature = ellmer::type_object(name = ellmer::type_string(
      "A function, button, component, material, shape or colour the remote could have, such as 'LCD display' or 'jog dial'")),
    PowerSource = ellmer::type_object(name = ellmer::type_string("Such as 'regular battery', 'kinetic battery', 'solar cell'")),
    Task = ellmer::type_object(name = ellmer::type_string("A piece of work someone takes on, such as 'components concept'")),
    UserGroup = ellmer::type_object(name = ellmer::type_string("A group of potential users, such as 'people aged 15 to 35'"))
  ),
  relations = list(
    HAS_FEATURE = myc_relation("Remote", "Feature", "The team decided the remote will have this"),
    EXCLUDES = myc_relation("Remote", "Feature", "The team decided the remote will not have this"),
    POWERED_BY = myc_relation("Remote", "PowerSource", "The remote's chosen power source", one_per = "from"),
    RESPONSIBLE_FOR = myc_relation("Person", "Task", "The person is assigned or takes on the task", one_per = "to"),
    PREFERS = myc_relation(c("UserGroup", "Person"), "Feature",
      "The group or person wants or prefers this, as research or the speaker says")
  )
)

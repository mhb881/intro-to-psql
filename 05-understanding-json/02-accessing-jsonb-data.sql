select * from products;

select id, "name", metatdata from products;

select id, "name", metadata -> 'price' as price from products;

select id, "name", metadata -> 'specs' as specs from products;

select id, "name", pg_typeof(metadata -> 'specs') as specs_type
from products;

select id, "name", metadata -> 'specs' -> 'ram' from products;

select id, "name", metadata -> 'specs' ->> 'ram' from products;

select id, "name", pg_typeof(metadata -> 'specs' -> 'ram') as ram_type
from products;

select id, "name", pg_typeof(metadata -> 'specs' ->> 'ram') as ram_type
from products;

select
    id,
    "name",
    metadata -> 'specs' ->> 'dpi',
    pg_typeof(metadata -> 'specs' ->> 'dpi') as dpi_type
from products;

select id, "name", (metadata -> 'specs' ->> 'dpi')::integer, pg_typeof(
        (metadata -> 'specs' ->> 'dpi')::integer
    ) as dpi_type
from products;

select
    id,
    "name",
    metadata,
    metadata#>'{specs,foo,bar}'
from products;

select id, "name",

#>>'{specs,foo,bar}'
#>>'{specs,foo,bar}'
#>>'{specs,foo,bar}'
#>>'{specs,foo,bar}'
#>>'{specs,foo,bar}'
#>>'{specs,foo,bar}'
metadata#>>'{specs,foo,bar}'
from products;

select id, "name", (metadata ->> 'price')::INTEGER as price, metadata
from products
where (metadata ->> 'price')::INTEGER < 100;
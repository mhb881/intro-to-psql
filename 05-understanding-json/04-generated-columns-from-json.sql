select *, (metadata ->> 'price')::INTEGER as price from products;

alter Table products
add COLUMN price INTEGER generated always as (
    (metadata ->> 'price')::INTEGER
) stored;

select * from products;

select id, name, price from products;

update products
set
    metadata = metadata || '{"price":79}'
WHERE
    id = 1
returning
    id,
    price;

select * from products WHERE id = 1

update products
set
    price = 799
WHERE
    id = 1
returning
    id,
    price;
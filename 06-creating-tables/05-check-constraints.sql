drop table if exists products_demo;

create table products_demo (
    id BIGINT Generated Always as IDENTITY PRIMARY KEY,
    name TEXT not null,
    price NUMERIC(10, 2) not NULL check (price >= 0),
    sale_price NUMERIC(10, 2) check (sale_price > 0),
    -- table level check constraint
    constraint sale_price_must_be_lower check (
        sale_price is NULL
        or sale_price <= price
    )
)

insert into products_demo (name, price) VALUES ('foo', -10);

insert into
    products_demo (name, price, sale_price)
VALUES ('bar', 10, 11);

Create table users_demo (
    id BIGINT Generated Always as IDENTITY PRIMARY KEY,
    email TEXT check (email like '%@%')
)
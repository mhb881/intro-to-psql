-- JSONB：一次 http 请求更新 JSON 数据
select * from products where id = 1;

update products
set
    metadata = metadata || '{"price": 799}'
where
    id = 1
returning
    *;

update products
set
    metadata = metadata - 'price'
where
    id = 1
returning
    *;

-- 如何更新嵌套的json呢？
update products
set
    metadata = jsonb_set(
        metadata,
        '{specs,ram}',
        '"32GB"'
    )
where
    id = 1
returning
    *;

update products
set
    metadata = jsonb_set(
        metadata,
        '{specs,foobar}',
        '"FGB"'
    )
where
    id = 1
returning
    *;

update products
set
    metadata = jsonb_set(
        metadata,
        '{price}',
        to_jsonb(
            (metadata ->> 'price')::INTEGER + 100
        )
    )
where
    id = 1
returning
    *;

select * from products where id = 1;
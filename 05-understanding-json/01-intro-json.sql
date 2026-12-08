-- json 会 preserve 数据的原始格式，本质上是 Text
insert into
    users_json (data)
VALUES (
        '{"name": "Alice",    "age": 30, "city": "NYC"}'
    );

insert into
    users_json (data)
VALUES (
        '{"name": "John Doe", "age": 24, "name": "Bob"}'
    );

select * from users_json;

-- jsonb 会 parse 数据和标准化数据，然后再存储到数据库中，本质上是 Binary data
insert into
    users_jsonb (data)
VALUES (
        '{"name": "Alice",    "age": 30, "city": "NYC"}'
    );

insert into
    users_jsonb (data)
VALUES (
        '{"name": "John Doe", "age": 24, "name": "Bob"}'
    );

select * from users_jsonb;
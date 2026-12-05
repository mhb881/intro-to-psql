insert into users (name, email) VALUES ('foo', 'foo@example.com');

insert into users (name, email) VALUES ('foo1', 'foo1@example.com');

insert into users (name, email) VALUES ('foo2', 'foo2@example.com');

select * from users order by id DESC LIMIT 10;

-- better way to insert multiple rows
insert into
    users (name, email)
VALUES ('foo', 'foo@example.com'),
    ('foo1', 'foo1@example.com'),
    ('foo2', 'foo2@example.com');

select * from users order by id DESC LIMIT 10;

-- 将插入和查询两个操作，通过 returning 关键字，实现一次查询完成
insert into
    users (name, email)
VALUES ('foo3', 'foo3@example.com')
returning
    *;
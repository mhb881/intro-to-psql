select * from users ORDER BY id ASC LIMIT 10;

-- 永远不要这样做，因为会更新所有用户的邮箱
-- update users set email = 'yesenia@example.com';

-- update 必须有 where 子句，否则会更新所有记录
update users set email = 'yesenia@example.com' where id = 1;

-- 现实中的复杂例子
update users
set
    expired = true
where
    created_at < NOW() - INTERVAL '30 days'
    and is_paid = FALSE;

-- 先查询再更新
select * from users where id = 1;

update users set name = 'Yesenia S.' WHERE id = 1 returning *;
select * from users ORDER BY id ASC LIMIT 10;

select * from users ORDER BY id DESC LIMIT 10;

DELETE from users where id = 76 returning *;

-- soft delete
update users set is_deleted = true where id = 3;
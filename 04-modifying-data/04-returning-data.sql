SELECT * FROM current_employees ORDER BY id desc;

SELECT * FROM former_employees;

insert into
    current_employees (
        "name",
        email,
        department,
        hire_date
    )
VALUES (
        'Aaron',
        'aaron@example.com',
        'DB',
        '2026-12-06'
    )
RETURNING
    *;

update current_employees
SET
    email = 'aaronf@example.com'
WHERE
    id = 26
returnING
    id,
    new.email as new_email,
    old.email as old_email;

with
    archived as (
        DELETE from current_employees
        WHERE
            id = 26
        returning
            "name",
            email,
            department
    )
insert into
    former_employees ("name", email, department)
select *
from archived;

select * from former_employees ORDER BY id DESC;
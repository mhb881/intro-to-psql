-- bad way
insert into
    user_preferences (
        user_id,
        theme,
        notifications_enabled
    )
values (1, 'light', true);

select * from user_preferences;

update user_preferences set theme = 'dark' where user_id = 1;

-- do upsert
insert into
    user_preferences (
        user_id,
        theme,
        notifications_enabled
    )
values (1, 'light', true)
on CONFLICT (user_id) do
update
set
    theme = excluded.theme,
    notifications_enabled = excluded.notifications_enabled,
    updated_at = now();

insert into
    user_preferences (
        user_id,
        theme,
        notifications_enabled
    )
values (1, 'light', true)
on CONFLICT (user_id) do
update
set
    theme = user_preferences.theme,
    notifications_enabled = user_preferences.notifications_enabled,
    updated_at = now();

insert into
    user_preferences (
        user_id,
        theme,
        notifications_enabled
    )
values (1, 'light', true)
on CONFLICT (user_id) do NOTHING;
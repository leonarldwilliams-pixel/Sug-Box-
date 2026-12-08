-- Sug Box update. Run this AFTER setup.sql: Supabase > SQL Editor > paste > Run.

create table builds(
  idea_id bigint references ideas on delete cascade,
  user_id uuid references profiles on delete cascade default auth.uid(),
  done boolean default false,
  primary key(idea_id, user_id));

create table saves(
  idea_id bigint references ideas on delete cascade,
  user_id uuid references profiles on delete cascade default auth.uid(),
  primary key(idea_id, user_id));

create table notifications(
  id bigint generated always as identity primary key,
  user_id uuid references profiles on delete cascade,
  actor uuid references profiles on delete cascade,
  type text, idea_id bigint references ideas on delete cascade,
  read boolean default false, created_at timestamptz default now());

alter table builds enable row level security;
alter table saves enable row level security;
alter table notifications enable row level security;

-- Builders: everyone can see them, only developers can add themselves
create policy "see builds" on builds for select using (true);
create policy "dev builds" on builds for insert with check (
  auth.uid() = user_id and exists (select 1 from profiles where id = auth.uid() and role = 'dev'));
create policy "finish build" on builds for update using (auth.uid() = user_id);
create policy "stop build" on builds for delete using (auth.uid() = user_id);

-- Saved ideas are private
create policy "see saves" on saves for select using (auth.uid() = user_id);
create policy "add save" on saves for insert with check (auth.uid() = user_id);
create policy "remove save" on saves for delete using (auth.uid() = user_id);

-- Notifications: you only see and clear your own
create policy "see notifications" on notifications for select using (auth.uid() = user_id);
create policy "read notifications" on notifications for update using (auth.uid() = user_id);

-- Make notifications automatically
create function notify() returns trigger language plpgsql security definer set search_path = public as $$
declare owner uuid; ty text; iid bigint; act uuid;
begin
  if tg_table_name = 'votes' then
    select user_id into owner from ideas where id = new.idea_id; ty := 'vote'; iid := new.idea_id; act := new.user_id;
  elsif tg_table_name = 'comments' then
    select user_id into owner from ideas where id = new.idea_id; ty := 'comment'; iid := new.idea_id; act := new.user_id;
  elsif tg_table_name = 'follows' then
    owner := new.following; ty := 'follow'; act := new.follower;
  elsif tg_table_name = 'builds' then
    select user_id into owner from ideas where id = new.idea_id; iid := new.idea_id; act := new.user_id;
    ty := case when tg_op = 'UPDATE' then 'done' else 'build' end;
  end if;
  if owner is not null and owner <> act then
    insert into notifications(user_id, actor, type, idea_id) values (owner, act, ty, iid);
  end if;
  return new;
end $$;

create trigger n_votes after insert on votes for each row execute function notify();
create trigger n_comments after insert on comments for each row execute function notify();
create trigger n_follows after insert on follows for each row execute function notify();
create trigger n_builds after insert or update of done on builds for each row execute function notify();

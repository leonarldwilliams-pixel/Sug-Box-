-- Sug Box database setup. Paste all of this in Supabase > SQL Editor > Run.

create table profiles(
  id uuid primary key references auth.users on delete cascade,
  name text, bio text default '', role text default 'person', avatar_url text);

create table ideas(
  id bigint generated always as identity primary key,
  user_id uuid references profiles(id) on delete cascade default auth.uid(),
  title text not null, body text default '', category text default 'app',
  status text default 'open', created_at timestamptz default now());

create table votes(
  idea_id bigint references ideas on delete cascade,
  user_id uuid references profiles on delete cascade default auth.uid(),
  primary key(idea_id, user_id));

create table comments(
  id bigint generated always as identity primary key,
  idea_id bigint references ideas on delete cascade,
  user_id uuid references profiles on delete cascade default auth.uid(),
  body text not null, created_at timestamptz default now());

create table follows(
  follower uuid references profiles on delete cascade default auth.uid(),
  following uuid references profiles on delete cascade,
  primary key(follower, following));

-- Everyone can read; only the owner can add or remove their own things
do $$ declare t text; begin
  foreach t in array array['profiles','ideas','votes','comments','follows'] loop
    execute format('alter table %I enable row level security', t);
    execute format('create policy "read" on %I for select using (true)', t);
  end loop;
end $$;

create policy "own profile" on profiles for update using (auth.uid() = id);
create policy "add idea" on ideas for insert with check (auth.uid() = user_id);
create policy "delete idea" on ideas for delete using (auth.uid() = user_id);
create policy "add vote" on votes for insert with check (auth.uid() = user_id);
create policy "remove vote" on votes for delete using (auth.uid() = user_id);
create policy "add comment" on comments for insert with check (auth.uid() = user_id);
create policy "delete comment" on comments for delete using (auth.uid() = user_id);
create policy "follow" on follows for insert with check (auth.uid() = follower);
create policy "unfollow" on follows for delete using (auth.uid() = follower);

-- Make a profile automatically when someone signs up
create function handle_new_user() returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into profiles(id, name, role)
  values (new.id, coalesce(new.raw_user_meta_data->>'name', 'New user'),
          case when new.raw_user_meta_data->>'role' = 'dev' then 'dev' else 'person' end);
  return new;
end $$;
create trigger on_signup after insert on auth.users for each row execute function handle_new_user();

-- Photo storage
insert into storage.buckets(id, name, public) values ('avatars', 'avatars', true);
create policy "see photos" on storage.objects for select using (bucket_id = 'avatars');
create policy "add photo" on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and name like auth.uid()::text || '%');
create policy "change photo" on storage.objects for update to authenticated
  using (bucket_id = 'avatars' and name like auth.uid()::text || '%');

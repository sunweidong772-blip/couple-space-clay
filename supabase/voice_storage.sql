-- 录音播报 Storage: 私有桶 voice-notes, 登录用户传自己目录, 对方凭签名链接下载
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('voice-notes', 'voice-notes', false, 10485760, array['audio/mp4','audio/m4a','audio/aac'])
on conflict (id) do update set public = false,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists voice_notes_insert_own on storage.objects;
create policy voice_notes_insert_own on storage.objects
  for insert to authenticated
  with check (bucket_id = 'voice-notes'
    and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists voice_notes_select_auth on storage.objects;
create policy voice_notes_select_auth on storage.objects
  for select to authenticated
  using (bucket_id = 'voice-notes');

drop policy if exists voice_notes_delete_own on storage.objects;
create policy voice_notes_delete_own on storage.objects
  for delete to authenticated
  using (bucket_id = 'voice-notes'
    and (storage.foldername(name))[1] = auth.uid()::text);

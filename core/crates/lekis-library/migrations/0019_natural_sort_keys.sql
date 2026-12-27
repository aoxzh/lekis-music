-- v1.8.0: Refresh persisted sort keys with natural numeric collation
-- (e.g. "Track 2" < "Track 10", "CD 2" < "CD 10") so existing libraries
-- adopt natural numeric sorting seamlessly without requiring a full rescan.

UPDATE track
SET title_sort_key = lekis_sort_key(title)
WHERE title GLOB '*[0-9０-９]*';

UPDATE album
SET sort_title = lekis_sort_key(title)
WHERE title GLOB '*[0-9０-９]*';

UPDATE artist
SET sort_name = lekis_sort_key(name)
WHERE name GLOB '*[0-9０-９]*';

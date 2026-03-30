-- Test CASCADE on delete

-- Create a new set of tables with cascade delete
CREATE TABLE tags (
  id    integer PRIMARY KEY,
  name  text NOT NULL
);

CREATE TABLE articles (
  id      serial PRIMARY KEY,
  title   text NOT NULL,
  tag_ids integer[] NOT NULL DEFAULT '{}'
);

CREATE EXTENSION IF NOT EXISTS intarray;

SELECT fkarray_create('public', 'articles', 'tag_ids', 'public', 'tags', 'id',
                       '{"on_delete": "cascade"}');

-- Set up data
INSERT INTO tags VALUES (1, 'news'), (2, 'sports'), (3, 'tech');
INSERT INTO articles (title, tag_ids) VALUES ('Article A', '{1,2}');
INSERT INTO articles (title, tag_ids) VALUES ('Article B', '{2,3}');
INSERT INTO articles (title, tag_ids) VALUES ('Article C', '{1}');

-- Delete tag 2 (sports) - should cascade and remove from arrays
DELETE FROM tags WHERE id = 2;

-- Verify: tag_ids should have 2 removed
SELECT title, tag_ids FROM articles ORDER BY id;

-- Delete tag 1 (news) - should cascade
DELETE FROM tags WHERE id = 1;

SELECT title, tag_ids FROM articles ORDER BY id;

-- Verify tags
SELECT * FROM tags ORDER BY id;

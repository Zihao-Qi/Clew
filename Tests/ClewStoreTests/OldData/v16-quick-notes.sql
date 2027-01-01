-- v16-quick-notes, as Clew v1.13.0 wrote it (scripts/make-old-data.sh). Never edit.
PRAGMA foreign_keys=OFF;
BEGIN TRANSACTION;
CREATE TABLE grdb_migrations (identifier TEXT NOT NULL PRIMARY KEY);
INSERT INTO grdb_migrations VALUES('v1');
INSERT INTO grdb_migrations VALUES('v2-rounds-titleOrigin');
INSERT INTO grdb_migrations VALUES('v3-reminders-settings');
INSERT INTO grdb_migrations VALUES('v4-later-reviews');
INSERT INTO grdb_migrations VALUES('v5-five-point-ratings');
INSERT INTO grdb_migrations VALUES('v6-watch-progress');
INSERT INTO grdb_migrations VALUES('v7-focus-sessions');
INSERT INTO grdb_migrations VALUES('v8-time-blocks');
INSERT INTO grdb_migrations VALUES('v9-time-slots');
INSERT INTO grdb_migrations VALUES('v10-plan-today-key');
INSERT INTO grdb_migrations VALUES('v11-goals-without-schedule');
INSERT INTO grdb_migrations VALUES('v12-one-day-reminders');
INSERT INTO grdb_migrations VALUES('v13-priority');
INSERT INTO grdb_migrations VALUES('v14-steps');
INSERT INTO grdb_migrations VALUES('v15-step-blocks');
INSERT INTO grdb_migrations VALUES('v16-quick-notes');
CREATE TABLE item (
    id          TEXT PRIMARY KEY NOT NULL,
    kind        TEXT NOT NULL CHECK (kind IN ('once', 'habit', 'goal', 'link')),
    title       TEXT NOT NULL,
    url         TEXT,
    note        TEXT,
    parentId    TEXT REFERENCES item(id),
    schedule    TEXT NOT NULL,   -- versioned JSON (Schedule)
    progress    TEXT NOT NULL,   -- versioned JSON (ProgressSpec)
    state       TEXT NOT NULL CHECK (state IN ('active', 'later', 'paused', 'archived')),
    plannedDay  TEXT,            -- YYYY-MM-DD
    sortKey     REAL NOT NULL,
    source      TEXT NOT NULL,
    externalRef TEXT,
    createdAt   DATETIME NOT NULL,
    updatedAt   DATETIME NOT NULL,
    deletedAt   DATETIME
, titleOrigin TEXT NOT NULL DEFAULT 'typed'
    CHECK (titleOrigin IN ('typed', 'fetched')), slot TEXT, priority INTEGER NOT NULL DEFAULT 0 CHECK (priority IN (0, 1)));
INSERT INTO item VALUES('F49A6868-5804-4686-889D-F5DE5127043B','habit','Stretch',NULL,NULL,NULL,'{"type":"daily","v":1}','{"type":"none","v":1}','active',NULL,1.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed','{"hour":18,"minute":0,"minutes":30}',0);
INSERT INTO item VALUES('9BBB4513-B15A-4637-9278-185A5E87B7DF','habit','Gym',NULL,NULL,NULL,'{"days":[1,4],"type":"weekdays","v":1}','{"type":"none","v":1}','active',NULL,2.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('508D9264-1E1B-4F61-90D1-B9BF90981BD1','goal','Read 30 pages',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"target":30,"type":"counter","v":1}','active',NULL,3.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('B78ABD24-AEEB-46FC-BEE0-8C44370E5EAB','goal','Short round',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"target":2,"type":"counter","v":1}','active',NULL,4.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('E99A5CBB-8D86-46CC-B03E-D44576798055','once','Pay rent',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',5.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('B23B86BC-D7C2-44E2-8CB6-819F03B8FC4F','once','Call Anna',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',6.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('E24C3BF6-C1C7-4A3D-9427-06BD742BAF00','once','Write the intro',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',7.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:45:00.000',NULL,'typed',NULL,1);
INSERT INTO item VALUES('0201C7D7-9F13-4268-98F9-E48A3A444EF5','once','Prepare the talk',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',8.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('CCAEECB7-7DC8-42BD-BC6D-8D2E42E3126E','once','Learn piano',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,9.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('24E5E084-A8ED-4B12-B490-10DD33F712E6','link','A page about birds','https://example.com/birds',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,10.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'fetched',NULL,0);
INSERT INTO item VALUES('0D071AC0-FD5D-4687-A6FD-E38FDF07F04E','link','example.com/team/plan-b','https://example.com/team/plan-b',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,11.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('386474D2-780A-44D6-B366-FA64DFA1B6DE','link','Fish, for the aquarium','https://example.com/fish',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,12.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('0BCD7A29-B9FE-4A02-AA73-25AEEA00D8B5','once','An old idea',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,13.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000','2026-11-02 14:00:00.000','typed',NULL,0);
INSERT INTO item VALUES('B02B9543-7FED-4751-A2E7-0C37E0E06CCF','link','How bridges stand','https://www.youtube.com/watch?v=aaaaaaaaaaa',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,14.0,'extension.youtube','aaaaaaaaaaa','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL,0);
INSERT INTO item VALUES('88F55F5F-BD67-4187-87C9-E768DA8175A5','link','Bread in a day','https://www.youtube.com/watch?v=bbbbbbbbbbb',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,15.0,'extension.youtube','bbbbbbbbbbb','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL,0);
INSERT INTO item VALUES('7B3859C6-72BD-4522-A95C-6422A8D79EEB','link','A post to read','https://x.com/i/status/1000000000000000001',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,16.0,'extension.x','1000000000000000001','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL,0);
INSERT INTO item VALUES('7AB98E79-AA59-4055-9051-033834FC998F','once','Book the train',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,17.0,'user',NULL,'2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('C419ADE2-50A7-441A-8B80-2FDA0EB15B8F','link','A long read','https://example.com/long-read',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,18.0,'extension.articles','example.com/long-read','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL,0);
CREATE TABLE plan (
    id        TEXT PRIMARY KEY NOT NULL,
    itemId    TEXT NOT NULL REFERENCES item(id),
    localDay  TEXT NOT NULL,
    at        DATETIME NOT NULL,
    source    TEXT NOT NULL,
    voidedAt  DATETIME
, todaySortKey REAL);
INSERT INTO "plan" VALUES('644B9A47-B705-495E-897A-BD9C25A6F47B','508D9264-1E1B-4F61-90D1-B9BF90981BD1','2026-11-02','2026-11-02 14:00:00.000','user',NULL,3.0);
INSERT INTO "plan" VALUES('60CB049F-71B8-4C59-8901-3B316BA9E045','B78ABD24-AEEB-46FC-BEE0-8C44370E5EAB','2026-11-02','2026-11-02 14:00:00.000','user',NULL,4.0);
INSERT INTO "plan" VALUES('E625C403-26A0-460F-8281-32A1BD09503D','508D9264-1E1B-4F61-90D1-B9BF90981BD1','2026-11-03','2026-11-03 14:00:00.000','user',NULL,9.0);
CREATE TABLE goalRound (
    id         TEXT PRIMARY KEY NOT NULL,
    itemId     TEXT NOT NULL REFERENCES item(id),
    startedAt  DATETIME NOT NULL,
    localDay   TEXT NOT NULL,
    target     INTEGER NOT NULL CHECK (target >= 1),
    source     TEXT NOT NULL,
    voidedAt   DATETIME
);
INSERT INTO goalRound VALUES('91F04CA5-E14A-41EA-ACD6-3D3B1FB5EEC4','B78ABD24-AEEB-46FC-BEE0-8C44370E5EAB','2026-11-02 14:41:00.000','2026-11-02',2,'user',NULL);
CREATE TABLE reminder (
    id         TEXT PRIMARY KEY NOT NULL,
    itemId     TEXT NOT NULL REFERENCES item(id),
    hour       INTEGER NOT NULL CHECK (hour BETWEEN 0 AND 23),
    minute     INTEGER NOT NULL CHECK (minute BETWEEN 0 AND 59),
    enabled    BOOLEAN NOT NULL,
    updatedAt  DATETIME NOT NULL,
    deletedAt  DATETIME
, day TEXT);
INSERT INTO reminder VALUES('E968266E-5873-4D98-88D6-8A4A0F636901','F49A6868-5804-4686-889D-F5DE5127043B',9,30,1,'2026-11-02 14:00:00.000',NULL,NULL);
INSERT INTO reminder VALUES('89CA6C43-76E9-4600-9DD8-5944EEFEEB8D','E99A5CBB-8D86-46CC-B03E-D44576798055',20,15,1,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL);
CREATE TABLE settings (
    key        TEXT PRIMARY KEY NOT NULL,
    value      TEXT NOT NULL,   -- JSON
    updatedAt  DATETIME NOT NULL
);
INSERT INTO settings VALUES('focusOffersBreak','false','2026-11-02 14:00:00.000');
INSERT INTO settings VALUES('ratingDots','true','2026-11-02 14:00:00.000');
INSERT INTO settings VALUES('listOrder.extension.youtube','["aaaaaaaaaaa","bbbbbbbbbbb"]','2026-11-02 14:45:00.000');
INSERT INTO settings VALUES('lastBookmarkClick.extension.x','1793630700.0','2026-11-02 14:45:00.000');
INSERT INTO settings VALUES('listOrder.extension.x','["1000000000000000001"]','2026-11-02 14:45:00.000');
INSERT INTO settings VALUES('listOrder.extension.articles','["example.com\/long-read"]','2026-11-02 14:45:00.000');
CREATE TABLE laterReview (
    id        TEXT PRIMARY KEY NOT NULL,
    itemId    TEXT NOT NULL REFERENCES item(id),
    decision  TEXT NOT NULL CHECK (decision IN ('keep', 'letGo')),
    at        DATETIME NOT NULL,
    localDay  TEXT NOT NULL,
    source    TEXT NOT NULL,
    voidedAt  DATETIME
);
CREATE TABLE IF NOT EXISTS "checkIn" (
    id          TEXT PRIMARY KEY NOT NULL,
    itemId      TEXT NOT NULL REFERENCES item(id),
    localDay    TEXT NOT NULL,
    at          DATETIME NOT NULL,
    timeZoneId  TEXT NOT NULL,
    amount      INTEGER NOT NULL DEFAULT 1 CHECK (amount >= 1),
    rating      INTEGER CHECK (rating BETWEEN 1 AND 5),
    ratedAt     DATETIME,
    source      TEXT NOT NULL,
    voidedAt    DATETIME,
    voidReason  TEXT
);
INSERT INTO checkIn VALUES('AFA80EF1-D6AB-491B-92BD-70879BF53814','E99A5CBB-8D86-46CC-B03E-D44576798055','2026-11-02','2026-11-02 14:30:00.000','America/New_York',1,5,'2026-11-02 14:30:00.000','user',NULL,NULL);
INSERT INTO checkIn VALUES('75FA7EBB-B911-46DD-93B1-AA51CC343ED9','9BBB4513-B15A-4637-9278-185A5E87B7DF','2026-11-02','2026-11-02 14:30:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('B603F4A1-14C1-415C-94EA-BF96487299BB','B23B86BC-D7C2-44E2-8CB6-819F03B8FC4F','2026-11-02','2026-11-02 14:30:00.000','America/New_York',1,NULL,NULL,'user','2026-11-02 14:40:00.000','undo');
INSERT INTO checkIn VALUES('B1E41A35-B9F5-4D2F-926E-C332043DCAD2','508D9264-1E1B-4F61-90D1-B9BF90981BD1','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('FDB81112-B281-4F60-B881-80F129FA4595','508D9264-1E1B-4F61-90D1-B9BF90981BD1','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('25F9EA54-F2E4-4AB5-B133-25D5694F18F5','508D9264-1E1B-4F61-90D1-B9BF90981BD1','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('A6BD6DF7-6574-4FF0-AD52-2CCB94282E68','B78ABD24-AEEB-46FC-BEE0-8C44370E5EAB','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('A42CD347-F0EA-44C8-BFF5-223959941845','B78ABD24-AEEB-46FC-BEE0-8C44370E5EAB','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('F6E87F81-4F4B-40C0-BDD2-E9FCF1E1A9F4','B78ABD24-AEEB-46FC-BEE0-8C44370E5EAB','2026-11-02','2026-11-02 14:42:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('B5599441-1D8D-407D-AD4D-FB2606533D49','E24C3BF6-C1C7-4A3D-9427-06BD742BAF00','2026-11-02','2026-11-02 16:00:00.000','America/New_York',1,NULL,NULL,'timeline',NULL,NULL);
INSERT INTO checkIn VALUES('4AE8DEF4-2AEB-490E-BABC-DB89E6EB67A2','F49A6868-5804-4686-889D-F5DE5127043B','2026-11-03','2026-11-03 14:00:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('31070499-E478-473D-A3B0-342EF06EB20A','F49A6868-5804-4686-889D-F5DE5127043B','2026-11-02','2026-11-03 14:00:00.000','America/New_York',1,NULL,NULL,'addedLater',NULL,NULL);
CREATE TABLE watchProgress (
    itemId      TEXT PRIMARY KEY NOT NULL REFERENCES item(id),
    fraction    REAL NOT NULL CHECK (fraction BETWEEN 0 AND 1),
    observedAt  DATETIME NOT NULL,
    source      TEXT NOT NULL
);
INSERT INTO watchProgress VALUES('B02B9543-7FED-4751-A2E7-0C37E0E06CCF',0.4000000000000000222,'2026-11-02 14:45:00.000','extension.youtube');
CREATE TABLE focusSession (
    id        TEXT PRIMARY KEY NOT NULL,
    itemId    TEXT NOT NULL REFERENCES item(id),
    localDay  TEXT NOT NULL,
    at        DATETIME NOT NULL,
    minutes   INTEGER NOT NULL CHECK (minutes BETWEEN 1 AND 720),
    kind      TEXT NOT NULL CHECK (kind IN ('timer', 'manual')),
    voidedAt  DATETIME
);
INSERT INTO focusSession VALUES('AB83FAEE-DE4D-4CA8-9D6B-A6B35D9A497A','E99A5CBB-8D86-46CC-B03E-D44576798055','2026-11-02','2026-11-02 14:42:00.000',25,'manual',NULL);
INSERT INTO focusSession VALUES('62CDAE24-291B-40B7-8D71-3FE236D4917B','E99A5CBB-8D86-46CC-B03E-D44576798055','2026-11-02','2026-11-02 14:45:00.000',90,'manual','2026-11-02 14:45:00.000');
CREATE TABLE timeBlock (
    id         TEXT PRIMARY KEY NOT NULL,
    itemId     TEXT NOT NULL REFERENCES item(id),
    localDay   TEXT NOT NULL,
    start      DATETIME NOT NULL,
    minutes    INTEGER NOT NULL CHECK (minutes BETWEEN 15 AND 1500 AND minutes % 15 = 0),
    placedAt   DATETIME NOT NULL,
    updatedAt  DATETIME NOT NULL,
    decidedAt  DATETIME,
    tickId     TEXT REFERENCES checkIn(id),
    coverId    TEXT REFERENCES checkIn(id),
    removedAt  DATETIME
, origin TEXT NOT NULL DEFAULT 'hand' CHECK (origin IN ('hand', 'slot')), touchedAt DATETIME, askedAt DATETIME, releasedAt DATETIME, stepId TEXT REFERENCES step(id), stepTickId TEXT REFERENCES stepTick(id));
INSERT INTO timeBlock VALUES('42E9C507-8127-4FC5-BF33-2E7F4F84C189','E24C3BF6-C1C7-4A3D-9427-06BD742BAF00','2026-11-02','2026-11-02 15:00:00.000',45,'2026-11-02 14:00:00.000','2026-11-02 16:00:00.000','2026-11-02 16:00:00.000','B5599441-1D8D-407D-AD4D-FB2606533D49',NULL,NULL,'hand',NULL,NULL,NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('864408C2-02BD-4AB8-82F2-48F8B5AD34B2','F49A6868-5804-4686-889D-F5DE5127043B','2026-11-02','2026-11-02 23:00:00.000',30,'2026-11-02 16:00:00.000','2026-11-03 14:00:00.000','2026-11-03 14:00:00.000',NULL,NULL,NULL,'slot',NULL,NULL,NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('120E4870-2C3A-4F6F-9D33-65B828DD2208','F49A6868-5804-4686-889D-F5DE5127043B','2026-11-03','2026-11-03 23:00:00.000',30,'2026-11-03 14:00:00.000','2026-11-03 14:00:00.000',NULL,NULL,NULL,NULL,'slot',NULL,NULL,NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('5821F9B7-81BE-48FB-869A-C5995743BBF3','0201C7D7-9F13-4268-98F9-E48A3A444EF5','2026-11-03','2026-11-03 20:00:00.000',30,'2026-11-03 14:00:00.000','2026-11-03 14:00:00.000',NULL,NULL,NULL,NULL,'hand',NULL,NULL,NULL,'40A89D8D-F324-4E9A-85B2-A3E506EB7381',NULL);
INSERT INTO timeBlock VALUES('31FCE30A-BC2A-4FB7-9BB0-EEB4675138F7','508D9264-1E1B-4F61-90D1-B9BF90981BD1','2026-11-03','2026-11-04 02:00:00.000',60,'2026-11-03 17:00:00.000','2026-11-03 17:00:00.000',NULL,NULL,NULL,NULL,'hand',NULL,NULL,NULL,NULL,NULL);
CREATE TABLE step (
    id         TEXT PRIMARY KEY NOT NULL,
    taskId     TEXT NOT NULL REFERENCES item(id),
    title      TEXT NOT NULL,
    sortKey    REAL NOT NULL,
    createdAt  DATETIME NOT NULL,
    updatedAt  DATETIME NOT NULL,
    deletedAt  DATETIME
);
INSERT INTO step VALUES('0C67E7B2-A09A-4507-94DB-E0F6E5AC3FD7','0201C7D7-9F13-4268-98F9-E48A3A444EF5','Outline',1.0,'2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL);
INSERT INTO step VALUES('40A89D8D-F324-4E9A-85B2-A3E506EB7381','0201C7D7-9F13-4268-98F9-E48A3A444EF5','First draft',2.0,'2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL);
INSERT INTO step VALUES('BB254E04-0735-494A-AB56-4E4F8D7FDDFE','0201C7D7-9F13-4268-98F9-E48A3A444EF5','A step too many',3.0,'2026-11-02 14:45:00.000','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000');
CREATE TABLE stepTick (
    id                 TEXT PRIMARY KEY NOT NULL,
    stepId             TEXT NOT NULL REFERENCES step(id),
    taskId             TEXT NOT NULL REFERENCES item(id),
    localDay           TEXT NOT NULL,
    at                 DATETIME NOT NULL,
    source             TEXT NOT NULL,
    finishedCheckInId  TEXT REFERENCES checkIn(id),
    voidedAt           DATETIME
);
INSERT INTO stepTick VALUES('ABE879E9-58C4-464A-9BEB-E6887035A081','0C67E7B2-A09A-4507-94DB-E0F6E5AC3FD7','0201C7D7-9F13-4268-98F9-E48A3A444EF5','2026-11-02','2026-11-02 14:45:00.000','user',NULL,NULL);
CREATE TABLE quickNote (
    id            TEXT PRIMARY KEY NOT NULL,
    text          TEXT NOT NULL,
    createdAt     DATETIME NOT NULL,
    duringItemId  TEXT,
    duringTitle   TEXT,
    doneAt        DATETIME,
    taskId        TEXT,
    madeTo        TEXT CHECK (madeTo IN ('today', 'later')),
    updatedAt     DATETIME NOT NULL,
    deletedAt     DATETIME
);
INSERT INTO quickNote VALUES('CE0B758F-C529-42D5-BF79-831BBD0E9BDE','Ask about the window','2026-11-02 14:45:00.000','E24C3BF6-C1C7-4A3D-9427-06BD742BAF00','Write the intro',NULL,NULL,NULL,'2026-11-02 14:45:00.000',NULL);
INSERT INTO quickNote VALUES('B389C3A3-4028-47C0-AB80-2435B14097DD','Buy stamps','2026-11-02 14:45:00.000',NULL,NULL,'2026-11-02 14:45:00.000',NULL,NULL,'2026-11-02 14:45:00.000',NULL);
INSERT INTO quickNote VALUES('ADDDA761-F1F7-4EC8-B67B-6374314A35C8','Never mind','2026-11-02 14:45:00.000',NULL,NULL,NULL,NULL,NULL,'2026-11-02 14:45:00.000','2026-11-02 14:45:00.000');
INSERT INTO quickNote VALUES('4D892368-FCDF-4C43-8845-7A3ECD51FF5D','Book the train','2026-11-02 14:45:00.000',NULL,NULL,'2026-11-02 14:45:00.000','7AB98E79-AA59-4055-9051-033834FC998F','later','2026-11-02 14:45:00.000',NULL);
CREATE TRIGGER item_no_delete BEFORE DELETE ON item
BEGIN SELECT RAISE(ABORT, 'items are soft-deleted, never deleted'); END;
CREATE TRIGGER plan_no_delete BEFORE DELETE ON plan
BEGIN SELECT RAISE(ABORT, 'facts are never deleted'); END;
CREATE TRIGGER plan_void_monotonic BEFORE UPDATE ON plan
WHEN OLD.voidedAt IS NOT NULL AND NEW.voidedAt IS NOT OLD.voidedAt
BEGIN SELECT RAISE(ABORT, 'voids are monotonic'); END;
CREATE TRIGGER goalRound_no_delete BEFORE DELETE ON goalRound
BEGIN SELECT RAISE(ABORT, 'facts are never deleted'); END;
CREATE TRIGGER goalRound_substance_immutable BEFORE UPDATE ON goalRound
WHEN NEW.id IS NOT OLD.id OR NEW.itemId IS NOT OLD.itemId
  OR NEW.startedAt IS NOT OLD.startedAt OR NEW.localDay IS NOT OLD.localDay
  OR NEW.target IS NOT OLD.target OR NEW.source IS NOT OLD.source
BEGIN SELECT RAISE(ABORT, 'fact substance is immutable'); END;
CREATE TRIGGER goalRound_void_monotonic BEFORE UPDATE ON goalRound
WHEN OLD.voidedAt IS NOT NULL AND NEW.voidedAt IS NOT OLD.voidedAt
BEGIN SELECT RAISE(ABORT, 'voids are monotonic'); END;
CREATE TRIGGER reminder_no_delete BEFORE DELETE ON reminder
BEGIN SELECT RAISE(ABORT, 'reminders are soft-deleted, never deleted'); END;
CREATE TRIGGER laterReview_no_delete BEFORE DELETE ON laterReview
BEGIN SELECT RAISE(ABORT, 'facts are never deleted'); END;
CREATE TRIGGER laterReview_substance_immutable BEFORE UPDATE ON laterReview
WHEN NEW.id IS NOT OLD.id OR NEW.itemId IS NOT OLD.itemId OR NEW.decision IS NOT OLD.decision
  OR NEW.at IS NOT OLD.at OR NEW.localDay IS NOT OLD.localDay OR NEW.source IS NOT OLD.source
BEGIN SELECT RAISE(ABORT, 'fact substance is immutable'); END;
CREATE TRIGGER laterReview_void_monotonic BEFORE UPDATE ON laterReview
WHEN OLD.voidedAt IS NOT NULL AND NEW.voidedAt IS NOT OLD.voidedAt
BEGIN SELECT RAISE(ABORT, 'voids are monotonic'); END;
CREATE TRIGGER checkIn_no_delete BEFORE DELETE ON checkIn
BEGIN SELECT RAISE(ABORT, 'facts are never deleted'); END;
CREATE TRIGGER checkIn_substance_immutable BEFORE UPDATE ON checkIn
WHEN NEW.id IS NOT OLD.id OR NEW.itemId IS NOT OLD.itemId
  OR NEW.localDay IS NOT OLD.localDay OR NEW.at IS NOT OLD.at
  OR NEW.timeZoneId IS NOT OLD.timeZoneId OR NEW.amount IS NOT OLD.amount
  OR NEW.source IS NOT OLD.source
BEGIN SELECT RAISE(ABORT, 'fact substance is immutable'); END;
CREATE TRIGGER checkIn_void_monotonic BEFORE UPDATE ON checkIn
WHEN OLD.voidedAt IS NOT NULL
  AND (NEW.voidedAt IS NOT OLD.voidedAt OR NEW.voidReason IS NOT OLD.voidReason)
BEGIN SELECT RAISE(ABORT, 'voids are monotonic'); END;
CREATE TRIGGER focusSession_no_delete BEFORE DELETE ON focusSession
BEGIN SELECT RAISE(ABORT, 'facts are never deleted'); END;
CREATE TRIGGER focusSession_substance_immutable BEFORE UPDATE ON focusSession
WHEN NEW.id IS NOT OLD.id OR NEW.itemId IS NOT OLD.itemId OR NEW.localDay IS NOT OLD.localDay
  OR NEW.at IS NOT OLD.at OR NEW.minutes IS NOT OLD.minutes OR NEW.kind IS NOT OLD.kind
BEGIN SELECT RAISE(ABORT, 'fact substance is immutable'); END;
CREATE TRIGGER focusSession_void_monotonic BEFORE UPDATE ON focusSession
WHEN OLD.voidedAt IS NOT NULL AND NEW.voidedAt IS NOT OLD.voidedAt
BEGIN SELECT RAISE(ABORT, 'voids are monotonic'); END;
CREATE TRIGGER timeBlock_no_delete BEFORE DELETE ON timeBlock
BEGIN SELECT RAISE(ABORT, 'time blocks are removed with a tombstone, never deleted'); END;
CREATE TRIGGER plan_substance_immutable BEFORE UPDATE ON plan
WHEN NEW.id IS NOT OLD.id OR NEW.itemId IS NOT OLD.itemId
  OR NEW.localDay IS NOT OLD.localDay OR NEW.at IS NOT OLD.at
  OR NEW.source IS NOT OLD.source OR NEW.todaySortKey IS NOT OLD.todaySortKey
BEGIN SELECT RAISE(ABORT, 'fact substance is immutable'); END;
CREATE TRIGGER step_no_delete BEFORE DELETE ON step
BEGIN SELECT RAISE(ABORT, 'steps are removed with a tombstone, never deleted'); END;
CREATE TRIGGER step_fixed BEFORE UPDATE ON step
WHEN NEW.id IS NOT OLD.id OR NEW.taskId IS NOT OLD.taskId OR NEW.createdAt IS NOT OLD.createdAt
BEGIN SELECT RAISE(ABORT, 'a step keeps its task'); END;
CREATE TRIGGER stepTick_no_delete BEFORE DELETE ON stepTick
BEGIN SELECT RAISE(ABORT, 'facts are never deleted'); END;
CREATE TRIGGER stepTick_substance_immutable BEFORE UPDATE ON stepTick
WHEN NEW.id IS NOT OLD.id OR NEW.stepId IS NOT OLD.stepId OR NEW.taskId IS NOT OLD.taskId
  OR NEW.localDay IS NOT OLD.localDay OR NEW.at IS NOT OLD.at OR NEW.source IS NOT OLD.source
  OR NEW.finishedCheckInId IS NOT OLD.finishedCheckInId
BEGIN SELECT RAISE(ABORT, 'fact substance is immutable'); END;
CREATE TRIGGER stepTick_void_monotonic BEFORE UPDATE ON stepTick
WHEN OLD.voidedAt IS NOT NULL AND NEW.voidedAt IS NOT OLD.voidedAt
BEGIN SELECT RAISE(ABORT, 'voids are monotonic'); END;
CREATE TRIGGER timeBlock_fixed BEFORE UPDATE ON timeBlock
WHEN NEW.id IS NOT OLD.id OR NEW.itemId IS NOT OLD.itemId OR NEW.localDay IS NOT OLD.localDay
  OR NEW.placedAt IS NOT OLD.placedAt OR NEW.stepId IS NOT OLD.stepId
BEGIN SELECT RAISE(ABORT, 'a time block keeps its task, step, day and placing'); END;
CREATE TRIGGER quickNote_no_delete BEFORE DELETE ON quickNote
BEGIN SELECT RAISE(ABORT, 'notes are removed with a tombstone, never deleted'); END;
CREATE TRIGGER quickNote_fixed BEFORE UPDATE ON quickNote
WHEN NEW.id IS NOT OLD.id OR NEW.createdAt IS NOT OLD.createdAt
  OR NEW.duringItemId IS NOT OLD.duringItemId OR NEW.duringTitle IS NOT OLD.duringTitle
BEGIN SELECT RAISE(ABORT, 'a note keeps when and during what it was written'); END;
CREATE UNIQUE INDEX item_source_externalRef ON item(source, externalRef)
    WHERE externalRef IS NOT NULL;
CREATE INDEX item_state ON item(state) WHERE deletedAt IS NULL;
CREATE INDEX plan_item ON plan(itemId);
CREATE INDEX goalRound_item ON goalRound(itemId, startedAt);
CREATE UNIQUE INDEX reminder_item ON reminder(itemId) WHERE deletedAt IS NULL;
CREATE INDEX laterReview_item ON laterReview(itemId);
CREATE INDEX checkIn_item_day ON checkIn(itemId, localDay);
CREATE INDEX focusSession_item ON focusSession(itemId, localDay);
CREATE INDEX timeBlock_day ON timeBlock(localDay, start);
CREATE INDEX step_task ON step(taskId);
CREATE INDEX stepTick_task ON stepTick(taskId);
COMMIT;

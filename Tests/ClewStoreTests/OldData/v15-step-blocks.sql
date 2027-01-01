-- v15-step-blocks, as Clew v1.9.0 wrote it (scripts/make-old-data.sh). Never edit.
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
INSERT INTO item VALUES('C26D4D50-2D52-40B1-B273-30B7D1908CD3','habit','Stretch',NULL,NULL,NULL,'{"type":"daily","v":1}','{"type":"none","v":1}','active',NULL,1.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed','{"hour":18,"minute":0,"minutes":30}',0);
INSERT INTO item VALUES('29DF1365-3E8D-455E-9510-39272A424FA1','habit','Gym',NULL,NULL,NULL,'{"days":[1,4],"type":"weekdays","v":1}','{"type":"none","v":1}','active',NULL,2.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('8648470D-7F5F-403F-BF10-FFF39AD0860F','goal','Read 30 pages',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"target":30,"type":"counter","v":1}','active',NULL,3.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('49E71443-2848-4DCF-A9F5-72465EF0BD57','goal','Short round',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"target":2,"type":"counter","v":1}','active',NULL,4.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('1C80A53B-DE9F-43FD-B438-AAED23968169','once','Pay rent',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',5.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('109BA071-8EFE-4157-9E8A-14A565F75C56','once','Call Anna',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',6.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('35263415-A45D-4D51-BDBF-6DC8E209A42C','once','Write the intro',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',7.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:45:00.000',NULL,'typed',NULL,1);
INSERT INTO item VALUES('62E7082B-6380-4188-88BA-84EE65500EE1','once','Prepare the talk',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',8.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('FB228D39-D696-40E4-B635-1221C653B430','once','Learn piano',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,9.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('D87CCBFB-B0A3-4A34-AF45-BA2F6EEB3C7F','link','A page about birds','https://example.com/birds',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,10.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'fetched',NULL,0);
INSERT INTO item VALUES('18DB1A31-3633-4655-B9C2-637BE6C07296','link','example.com/team/plan-b','https://example.com/team/plan-b',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,11.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('598E149E-C2B1-4D01-8731-71DBA12A36C8','link','Fish, for the aquarium','https://example.com/fish',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,12.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('647CFDE0-C2AE-4148-8F33-0D6759957A50','once','An old idea',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,13.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000','2026-11-02 14:00:00.000','typed',NULL,0);
INSERT INTO item VALUES('56D9C663-8F52-4797-B71D-D01F03B72776','link','How bridges stand','https://www.youtube.com/watch?v=aaaaaaaaaaa',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,14.0,'extension.youtube','aaaaaaaaaaa','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL,0);
INSERT INTO item VALUES('9ECFD1E5-0BDA-4188-9856-E37C8B9739EA','link','Bread in a day','https://www.youtube.com/watch?v=bbbbbbbbbbb',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,15.0,'extension.youtube','bbbbbbbbbbb','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL,0);
INSERT INTO item VALUES('A08CC31B-96F4-4F43-9476-866831957DEA','link','A post to read','https://x.com/i/status/1000000000000000001',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,16.0,'extension.x','1000000000000000001','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL,0);
CREATE TABLE plan (
    id        TEXT PRIMARY KEY NOT NULL,
    itemId    TEXT NOT NULL REFERENCES item(id),
    localDay  TEXT NOT NULL,
    at        DATETIME NOT NULL,
    source    TEXT NOT NULL,
    voidedAt  DATETIME
, todaySortKey REAL);
INSERT INTO "plan" VALUES('FD238BDE-833E-4844-B55A-80496D61B1B5','8648470D-7F5F-403F-BF10-FFF39AD0860F','2026-11-02','2026-11-02 14:00:00.000','user',NULL,3.0);
INSERT INTO "plan" VALUES('E8904976-E382-401C-BE73-8F4C90F86497','49E71443-2848-4DCF-A9F5-72465EF0BD57','2026-11-02','2026-11-02 14:00:00.000','user',NULL,4.0);
INSERT INTO "plan" VALUES('C1C4CC2F-F3C5-4C1E-8C7C-94A8851C3266','8648470D-7F5F-403F-BF10-FFF39AD0860F','2026-11-03','2026-11-03 14:00:00.000','user',NULL,9.0);
CREATE TABLE goalRound (
    id         TEXT PRIMARY KEY NOT NULL,
    itemId     TEXT NOT NULL REFERENCES item(id),
    startedAt  DATETIME NOT NULL,
    localDay   TEXT NOT NULL,
    target     INTEGER NOT NULL CHECK (target >= 1),
    source     TEXT NOT NULL,
    voidedAt   DATETIME
);
INSERT INTO goalRound VALUES('05703F62-160D-4744-8C81-73E877B8A9B5','49E71443-2848-4DCF-A9F5-72465EF0BD57','2026-11-02 14:41:00.000','2026-11-02',2,'user',NULL);
CREATE TABLE reminder (
    id         TEXT PRIMARY KEY NOT NULL,
    itemId     TEXT NOT NULL REFERENCES item(id),
    hour       INTEGER NOT NULL CHECK (hour BETWEEN 0 AND 23),
    minute     INTEGER NOT NULL CHECK (minute BETWEEN 0 AND 59),
    enabled    BOOLEAN NOT NULL,
    updatedAt  DATETIME NOT NULL,
    deletedAt  DATETIME
, day TEXT);
INSERT INTO reminder VALUES('8E882C5C-A3C0-408A-BCC1-BE26309D9D75','C26D4D50-2D52-40B1-B273-30B7D1908CD3',9,30,1,'2026-11-02 14:00:00.000',NULL,NULL);
INSERT INTO reminder VALUES('A3BA97A2-7272-4207-AE6E-78AD21076A9F','1C80A53B-DE9F-43FD-B438-AAED23968169',20,15,1,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL);
CREATE TABLE settings (
    key        TEXT PRIMARY KEY NOT NULL,
    value      TEXT NOT NULL,   -- JSON
    updatedAt  DATETIME NOT NULL
);
INSERT INTO settings VALUES('focusOffersBreak','false','2026-11-02 14:00:00.000');
INSERT INTO settings VALUES('ratingDots','true','2026-11-02 14:00:00.000');
INSERT INTO settings VALUES('listOrder.extension.youtube','["aaaaaaaaaaa","bbbbbbbbbbb"]','2026-11-02 14:45:00.000');
INSERT INTO settings VALUES('listOrder.extension.x','["1000000000000000001"]','2026-11-02 14:45:00.000');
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
INSERT INTO checkIn VALUES('E10163A5-5823-4B61-9A61-9F07F48B1D40','1C80A53B-DE9F-43FD-B438-AAED23968169','2026-11-02','2026-11-02 14:30:00.000','America/New_York',1,5,'2026-11-02 14:30:00.000','user',NULL,NULL);
INSERT INTO checkIn VALUES('C8DC4F18-938B-4392-AEBA-0ABBE0FBDFBE','29DF1365-3E8D-455E-9510-39272A424FA1','2026-11-02','2026-11-02 14:30:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('E9C8933A-71EC-4BAD-8EEA-0DA2BE99C27B','109BA071-8EFE-4157-9E8A-14A565F75C56','2026-11-02','2026-11-02 14:30:00.000','America/New_York',1,NULL,NULL,'user','2026-11-02 14:40:00.000','undo');
INSERT INTO checkIn VALUES('B48EF44E-34FB-43E9-BC2A-B81F20C8BBB9','8648470D-7F5F-403F-BF10-FFF39AD0860F','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('A28F763C-3920-468F-B7DC-09217CDCAE16','8648470D-7F5F-403F-BF10-FFF39AD0860F','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('505A6FD4-8B3B-4791-B46E-3C9ACC9F9BD4','8648470D-7F5F-403F-BF10-FFF39AD0860F','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('A52FF6FF-94CB-44DF-8D26-C120FBB7D53D','49E71443-2848-4DCF-A9F5-72465EF0BD57','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('D08F8BAB-081A-4AFB-BC90-BF227C6D39D4','49E71443-2848-4DCF-A9F5-72465EF0BD57','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('29E288A6-ED92-4D94-BF23-7A3D0E084DA1','49E71443-2848-4DCF-A9F5-72465EF0BD57','2026-11-02','2026-11-02 14:42:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('8142658B-A342-4FE0-B99F-6346CE9A34CC','35263415-A45D-4D51-BDBF-6DC8E209A42C','2026-11-02','2026-11-02 16:00:00.000','America/New_York',1,NULL,NULL,'timeline',NULL,NULL);
INSERT INTO checkIn VALUES('141B8006-CC7E-4E6E-9B92-7CB2A58B253C','C26D4D50-2D52-40B1-B273-30B7D1908CD3','2026-11-03','2026-11-03 14:00:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
CREATE TABLE watchProgress (
    itemId      TEXT PRIMARY KEY NOT NULL REFERENCES item(id),
    fraction    REAL NOT NULL CHECK (fraction BETWEEN 0 AND 1),
    observedAt  DATETIME NOT NULL,
    source      TEXT NOT NULL
);
INSERT INTO watchProgress VALUES('56D9C663-8F52-4797-B71D-D01F03B72776',0.4000000000000000222,'2026-11-02 14:45:00.000','extension.youtube');
CREATE TABLE focusSession (
    id        TEXT PRIMARY KEY NOT NULL,
    itemId    TEXT NOT NULL REFERENCES item(id),
    localDay  TEXT NOT NULL,
    at        DATETIME NOT NULL,
    minutes   INTEGER NOT NULL CHECK (minutes BETWEEN 1 AND 720),
    kind      TEXT NOT NULL CHECK (kind IN ('timer', 'manual')),
    voidedAt  DATETIME
);
INSERT INTO focusSession VALUES('14D2960B-552F-4273-A51D-0BE6C6587C7A','1C80A53B-DE9F-43FD-B438-AAED23968169','2026-11-02','2026-11-02 14:42:00.000',25,'manual',NULL);
INSERT INTO focusSession VALUES('694B1E78-A9AD-433B-BF10-27E644274C95','1C80A53B-DE9F-43FD-B438-AAED23968169','2026-11-02','2026-11-02 14:45:00.000',90,'manual','2026-11-02 14:45:00.000');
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
INSERT INTO timeBlock VALUES('F4F97E13-BAB8-4510-9AD3-C7EFEC6BE24C','35263415-A45D-4D51-BDBF-6DC8E209A42C','2026-11-02','2026-11-02 15:00:00.000',45,'2026-11-02 14:00:00.000','2026-11-02 16:00:00.000','2026-11-02 16:00:00.000','8142658B-A342-4FE0-B99F-6346CE9A34CC',NULL,NULL,'hand',NULL,NULL,NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('447FE38C-F983-4CA4-B547-5E2D91EBE8A5','C26D4D50-2D52-40B1-B273-30B7D1908CD3','2026-11-02','2026-11-02 23:00:00.000',30,'2026-11-02 16:00:00.000','2026-11-03 14:00:00.000','2026-11-03 14:00:00.000',NULL,NULL,NULL,'slot',NULL,NULL,NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('0E60A1B1-7766-47D0-846C-592FEBF843C5','C26D4D50-2D52-40B1-B273-30B7D1908CD3','2026-11-03','2026-11-03 23:00:00.000',30,'2026-11-03 14:00:00.000','2026-11-03 14:00:00.000',NULL,NULL,NULL,NULL,'slot',NULL,NULL,NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('ABADA95B-45DB-4049-AF69-EC200DF345AD','62E7082B-6380-4188-88BA-84EE65500EE1','2026-11-03','2026-11-03 20:00:00.000',30,'2026-11-03 14:00:00.000','2026-11-03 14:00:00.000',NULL,NULL,NULL,NULL,'hand',NULL,NULL,NULL,'17B7D776-6983-4197-A19C-09E1C3E8DA4A',NULL);
INSERT INTO timeBlock VALUES('DC28D8F0-2AFF-483E-98C1-F6D1E9E8BEE4','8648470D-7F5F-403F-BF10-FFF39AD0860F','2026-11-03','2026-11-04 02:00:00.000',60,'2026-11-03 17:00:00.000','2026-11-03 17:00:00.000',NULL,NULL,NULL,NULL,'hand',NULL,NULL,NULL,NULL,NULL);
CREATE TABLE step (
    id         TEXT PRIMARY KEY NOT NULL,
    taskId     TEXT NOT NULL REFERENCES item(id),
    title      TEXT NOT NULL,
    sortKey    REAL NOT NULL,
    createdAt  DATETIME NOT NULL,
    updatedAt  DATETIME NOT NULL,
    deletedAt  DATETIME
);
INSERT INTO step VALUES('0C8F3510-767F-4B95-8455-4DB171A15B7D','62E7082B-6380-4188-88BA-84EE65500EE1','Outline',1.0,'2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL);
INSERT INTO step VALUES('17B7D776-6983-4197-A19C-09E1C3E8DA4A','62E7082B-6380-4188-88BA-84EE65500EE1','First draft',2.0,'2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL);
INSERT INTO step VALUES('00CDE142-6C39-482A-8534-B6A74053E87E','62E7082B-6380-4188-88BA-84EE65500EE1','A step too many',3.0,'2026-11-02 14:45:00.000','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000');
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
INSERT INTO stepTick VALUES('4D711431-3F22-4164-ACDE-76F701C3197E','0C8F3510-767F-4B95-8455-4DB171A15B7D','62E7082B-6380-4188-88BA-84EE65500EE1','2026-11-02','2026-11-02 14:45:00.000','user',NULL,NULL);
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

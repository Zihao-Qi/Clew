-- v18-day-reflections, as Clew v1.17.0 wrote it (scripts/make-old-data.sh). Never edit.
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
INSERT INTO grdb_migrations VALUES('v17-day-records');
INSERT INTO grdb_migrations VALUES('v18-day-reflections');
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
INSERT INTO item VALUES('3FBAEB14-CACF-42F6-9CDB-4228B742A792','habit','Stretch',NULL,NULL,NULL,'{"type":"daily","v":1}','{"type":"none","v":1}','active',NULL,1.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed','{"hour":18,"minute":0,"minutes":30}',0);
INSERT INTO item VALUES('6C8D2B10-DA46-4369-A8BF-08584A3C319C','habit','Gym',NULL,NULL,NULL,'{"days":[1,4],"type":"weekdays","v":1}','{"type":"none","v":1}','active',NULL,2.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('D4FA6550-C1C0-423C-AD42-03CBCB0E0278','goal','Read 30 pages',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"target":30,"type":"counter","v":1}','active',NULL,3.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('AB3C6771-6DB8-4DEA-ACC8-FE4A36FB6F56','goal','Short round',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"target":2,"type":"counter","v":1}','active',NULL,4.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('A50E24C5-BBCD-4BF5-828B-C4CE5E1EA386','once','Pay rent',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',5.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('8DB5D18D-1CD2-4FEC-8D3B-AC3B6BED04E3','once','Call Anna',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,19.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-03 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('8616B122-DF73-40D8-824C-8D61863018EB','once','Write the intro',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',7.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:45:00.000',NULL,'typed',NULL,1);
INSERT INTO item VALUES('B66EACED-27FF-40A6-ABE8-8271E0DC33AC','once','Prepare the talk',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',8.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('C34D8587-A152-47BE-862F-AA23F595E10A','once','Learn piano',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,9.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('FE45DC3B-3183-457B-ACBE-1D48DE837A7A','link','A page about birds','https://example.com/birds',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,10.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'fetched',NULL,0);
INSERT INTO item VALUES('2D79DF96-9CF0-4C3C-8A86-0F853590B8A9','link','example.com/team/plan-b','https://example.com/team/plan-b',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,11.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('B544DE2B-8350-4ED3-9E56-C943578C1C6A','link','Fish, for the aquarium','https://example.com/fish',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,12.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('212B44B7-0896-4D46-9A17-579978AA1A32','once','An old idea',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,13.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000','2026-11-02 14:00:00.000','typed',NULL,0);
INSERT INTO item VALUES('9CE11E2D-A53A-4C92-B9C8-D3118E14520B','link','How bridges stand','https://www.youtube.com/watch?v=aaaaaaaaaaa',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,14.0,'extension.youtube','aaaaaaaaaaa','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL,0);
INSERT INTO item VALUES('7C13EEEA-A93A-4A2B-9F12-1115FC69A297','link','Bread in a day','https://www.youtube.com/watch?v=bbbbbbbbbbb',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,15.0,'extension.youtube','bbbbbbbbbbb','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL,0);
INSERT INTO item VALUES('4460F863-9A84-473C-A85B-1C1EA47C7F3D','link','A post to read','https://x.com/i/status/1000000000000000001',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,16.0,'extension.x','1000000000000000001','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL,0);
INSERT INTO item VALUES('DFC71145-AA73-4195-93D6-1AC289913D6F','once','Book the train',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,17.0,'user',NULL,'2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('9EAF7298-B6A2-41A6-8B3D-70012655F2C5','link','A long read','https://example.com/long-read',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,18.0,'extension.articles','example.com/long-read','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL,0);
CREATE TABLE plan (
    id        TEXT PRIMARY KEY NOT NULL,
    itemId    TEXT NOT NULL REFERENCES item(id),
    localDay  TEXT NOT NULL,
    at        DATETIME NOT NULL,
    source    TEXT NOT NULL,
    voidedAt  DATETIME
, todaySortKey REAL);
INSERT INTO "plan" VALUES('EF93A7FC-0FD1-490D-9F75-7074610912C6','D4FA6550-C1C0-423C-AD42-03CBCB0E0278','2026-11-02','2026-11-02 14:00:00.000','user',NULL,3.0);
INSERT INTO "plan" VALUES('42076A5B-254E-4981-BB7F-D76DC42F395B','AB3C6771-6DB8-4DEA-ACC8-FE4A36FB6F56','2026-11-02','2026-11-02 14:00:00.000','user',NULL,4.0);
INSERT INTO "plan" VALUES('C1CEE36A-0F87-4E02-91F8-507147187C21','D4FA6550-C1C0-423C-AD42-03CBCB0E0278','2026-11-03','2026-11-03 14:00:00.000','user',NULL,9.0);
INSERT INTO "plan" VALUES('68A2A430-C76A-4032-8C12-045DD3EE8206','8DB5D18D-1CD2-4FEC-8D3B-AC3B6BED04E3','2026-11-05','2026-11-03 14:00:00.000','user',NULL,NULL);
CREATE TABLE goalRound (
    id         TEXT PRIMARY KEY NOT NULL,
    itemId     TEXT NOT NULL REFERENCES item(id),
    startedAt  DATETIME NOT NULL,
    localDay   TEXT NOT NULL,
    target     INTEGER NOT NULL CHECK (target >= 1),
    source     TEXT NOT NULL,
    voidedAt   DATETIME
);
INSERT INTO goalRound VALUES('F676E5EE-74DB-44E1-A14A-2D1642F24501','AB3C6771-6DB8-4DEA-ACC8-FE4A36FB6F56','2026-11-02 14:41:00.000','2026-11-02',2,'user',NULL);
CREATE TABLE reminder (
    id         TEXT PRIMARY KEY NOT NULL,
    itemId     TEXT NOT NULL REFERENCES item(id),
    hour       INTEGER NOT NULL CHECK (hour BETWEEN 0 AND 23),
    minute     INTEGER NOT NULL CHECK (minute BETWEEN 0 AND 59),
    enabled    BOOLEAN NOT NULL,
    updatedAt  DATETIME NOT NULL,
    deletedAt  DATETIME
, day TEXT);
INSERT INTO reminder VALUES('C9E7650F-3234-42EA-ACD0-1BF2FF6EA8C1','3FBAEB14-CACF-42F6-9CDB-4228B742A792',9,30,1,'2026-11-02 14:00:00.000',NULL,NULL);
INSERT INTO reminder VALUES('B3AEFA61-5A72-47E6-A77B-8909E6EEBABE','A50E24C5-BBCD-4BF5-828B-C4CE5E1EA386',20,15,1,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL);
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
INSERT INTO checkIn VALUES('E4B9B8FF-B28A-4EEE-935B-6034984CF641','A50E24C5-BBCD-4BF5-828B-C4CE5E1EA386','2026-11-02','2026-11-02 14:30:00.000','America/New_York',1,5,'2026-11-02 14:30:00.000','user',NULL,NULL);
INSERT INTO checkIn VALUES('128D99C1-37BE-463B-9B44-C03EA2B8CD32','6C8D2B10-DA46-4369-A8BF-08584A3C319C','2026-11-02','2026-11-02 14:30:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('DB3D64BC-3881-4FAE-82AB-AA3A64F9C717','8DB5D18D-1CD2-4FEC-8D3B-AC3B6BED04E3','2026-11-02','2026-11-02 14:30:00.000','America/New_York',1,NULL,NULL,'user','2026-11-02 14:40:00.000','undo');
INSERT INTO checkIn VALUES('B30E18D6-03E5-461B-8664-D459CB1FCE60','D4FA6550-C1C0-423C-AD42-03CBCB0E0278','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('3BA575EF-5A9D-4DB8-BF98-D2E3528A4008','D4FA6550-C1C0-423C-AD42-03CBCB0E0278','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('8D84A2A7-1C36-414B-97B2-0BED4F3E74C8','D4FA6550-C1C0-423C-AD42-03CBCB0E0278','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('F75D7704-C120-4F36-935C-7DEE6A3A2748','AB3C6771-6DB8-4DEA-ACC8-FE4A36FB6F56','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('C222E658-A70C-4B8B-9D5D-DA9B283B7163','AB3C6771-6DB8-4DEA-ACC8-FE4A36FB6F56','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('0E958EC4-F9C2-44CD-B3DC-F5DEF3290847','AB3C6771-6DB8-4DEA-ACC8-FE4A36FB6F56','2026-11-02','2026-11-02 14:42:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('04BA470C-FBA7-4550-93DB-A5BC18A981C2','8616B122-DF73-40D8-824C-8D61863018EB','2026-11-02','2026-11-02 16:00:00.000','America/New_York',1,NULL,NULL,'timeline',NULL,NULL);
INSERT INTO checkIn VALUES('624DD1D6-B89E-4190-BA3F-91BA8AF17C0A','3FBAEB14-CACF-42F6-9CDB-4228B742A792','2026-11-03','2026-11-03 14:00:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('895AE98D-4D2C-45A1-8878-A7617582F502','3FBAEB14-CACF-42F6-9CDB-4228B742A792','2026-11-02','2026-11-03 14:00:00.000','America/New_York',1,NULL,NULL,'addedLater',NULL,NULL);
CREATE TABLE watchProgress (
    itemId      TEXT PRIMARY KEY NOT NULL REFERENCES item(id),
    fraction    REAL NOT NULL CHECK (fraction BETWEEN 0 AND 1),
    observedAt  DATETIME NOT NULL,
    source      TEXT NOT NULL
);
INSERT INTO watchProgress VALUES('9CE11E2D-A53A-4C92-B9C8-D3118E14520B',0.4000000000000000222,'2026-11-02 14:45:00.000','extension.youtube');
CREATE TABLE focusSession (
    id        TEXT PRIMARY KEY NOT NULL,
    itemId    TEXT NOT NULL REFERENCES item(id),
    localDay  TEXT NOT NULL,
    at        DATETIME NOT NULL,
    minutes   INTEGER NOT NULL CHECK (minutes BETWEEN 1 AND 720),
    kind      TEXT NOT NULL CHECK (kind IN ('timer', 'manual')),
    voidedAt  DATETIME
);
INSERT INTO focusSession VALUES('9CFB4771-1250-4459-99B0-66F4B3B1BB72','A50E24C5-BBCD-4BF5-828B-C4CE5E1EA386','2026-11-02','2026-11-02 14:42:00.000',25,'manual',NULL);
INSERT INTO focusSession VALUES('2950204A-001A-4098-93E7-573E55E29E44','A50E24C5-BBCD-4BF5-828B-C4CE5E1EA386','2026-11-02','2026-11-02 14:45:00.000',90,'manual','2026-11-02 14:45:00.000');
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
INSERT INTO timeBlock VALUES('02B6CF99-D349-4231-AD6B-83EEF760B6E8','8616B122-DF73-40D8-824C-8D61863018EB','2026-11-02','2026-11-02 15:00:00.000',45,'2026-11-02 14:00:00.000','2026-11-02 16:00:00.000','2026-11-02 16:00:00.000','04BA470C-FBA7-4550-93DB-A5BC18A981C2',NULL,NULL,'hand',NULL,NULL,NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('9DD6DE27-81AB-40DB-B41C-92919EB85112','3FBAEB14-CACF-42F6-9CDB-4228B742A792','2026-11-02','2026-11-02 23:00:00.000',30,'2026-11-02 16:00:00.000','2026-11-03 14:00:00.000','2026-11-03 14:00:00.000',NULL,NULL,NULL,'slot',NULL,NULL,NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('933AD3BE-6534-44C6-B9C1-7E5AA69CF62B','3FBAEB14-CACF-42F6-9CDB-4228B742A792','2026-11-03','2026-11-03 23:00:00.000',30,'2026-11-03 14:00:00.000','2026-11-03 14:00:00.000',NULL,NULL,NULL,NULL,'slot',NULL,NULL,NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('4B9EA71F-50C5-467B-96EE-E6F068C1F162','B66EACED-27FF-40A6-ABE8-8271E0DC33AC','2026-11-03','2026-11-03 20:00:00.000',30,'2026-11-03 14:00:00.000','2026-11-03 14:00:00.000',NULL,NULL,NULL,NULL,'hand',NULL,NULL,NULL,'68382081-8C4C-450E-AD32-CE8FD3A5D26B',NULL);
INSERT INTO timeBlock VALUES('0DD131AB-7F9B-477D-B302-BF31932EA6FF','8DB5D18D-1CD2-4FEC-8D3B-AC3B6BED04E3','2026-11-05','2026-11-05 19:00:00.000',30,'2026-11-03 14:00:00.000','2026-11-03 14:00:00.000',NULL,NULL,NULL,NULL,'hand',NULL,NULL,NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('542A6E4D-56AF-4F61-BE0A-B41463738ECC','D4FA6550-C1C0-423C-AD42-03CBCB0E0278','2026-11-03','2026-11-04 02:00:00.000',60,'2026-11-03 17:00:00.000','2026-11-03 17:00:00.000',NULL,NULL,NULL,NULL,'hand',NULL,NULL,NULL,NULL,NULL);
CREATE TABLE step (
    id         TEXT PRIMARY KEY NOT NULL,
    taskId     TEXT NOT NULL REFERENCES item(id),
    title      TEXT NOT NULL,
    sortKey    REAL NOT NULL,
    createdAt  DATETIME NOT NULL,
    updatedAt  DATETIME NOT NULL,
    deletedAt  DATETIME
);
INSERT INTO step VALUES('577050F3-68A7-4D58-BD19-6C9690CAC0E7','B66EACED-27FF-40A6-ABE8-8271E0DC33AC','Outline',1.0,'2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL);
INSERT INTO step VALUES('68382081-8C4C-450E-AD32-CE8FD3A5D26B','B66EACED-27FF-40A6-ABE8-8271E0DC33AC','First draft',2.0,'2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL);
INSERT INTO step VALUES('A192601F-1602-4FAA-B553-6CD2B44446F2','B66EACED-27FF-40A6-ABE8-8271E0DC33AC','A step too many',3.0,'2026-11-02 14:45:00.000','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000');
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
INSERT INTO stepTick VALUES('DB848C05-F4DB-4CE8-9FAC-790C09732C2D','577050F3-68A7-4D58-BD19-6C9690CAC0E7','B66EACED-27FF-40A6-ABE8-8271E0DC33AC','2026-11-02','2026-11-02 14:45:00.000','user',NULL,NULL);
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
INSERT INTO quickNote VALUES('82BEE03C-0F00-4C01-A02D-ED644DD727DC','Ask about the window','2026-11-02 14:45:00.000','8616B122-DF73-40D8-824C-8D61863018EB','Write the intro',NULL,NULL,NULL,'2026-11-02 14:45:00.000',NULL);
INSERT INTO quickNote VALUES('5FC53A28-1DB2-4C11-9FE5-E56458F7A27B','Buy stamps','2026-11-02 14:45:00.000',NULL,NULL,'2026-11-02 14:45:00.000',NULL,NULL,'2026-11-02 14:45:00.000',NULL);
INSERT INTO quickNote VALUES('4DF0207B-F92A-4C7A-AE90-3F2C30E75151','Never mind','2026-11-02 14:45:00.000',NULL,NULL,NULL,NULL,NULL,'2026-11-02 14:45:00.000','2026-11-02 14:45:00.000');
INSERT INTO quickNote VALUES('D1E7EE38-014A-4EF8-BA44-3E1D5542D837','Book the train','2026-11-02 14:45:00.000',NULL,NULL,'2026-11-02 14:45:00.000','DFC71145-AA73-4195-93D6-1AC289913D6F','later','2026-11-02 14:45:00.000',NULL);
CREATE TABLE dayRecord (
    localDay     TEXT PRIMARY KEY NOT NULL,
    itemIds      TEXT NOT NULL,
    priorityIds  TEXT NOT NULL,
    updatedAt    DATETIME NOT NULL
);
INSERT INTO dayRecord VALUES('2026-11-02','["8616B122-DF73-40D8-824C-8D61863018EB","3FBAEB14-CACF-42F6-9CDB-4228B742A792","6C8D2B10-DA46-4369-A8BF-08584A3C319C","D4FA6550-C1C0-423C-AD42-03CBCB0E0278","AB3C6771-6DB8-4DEA-ACC8-FE4A36FB6F56","A50E24C5-BBCD-4BF5-828B-C4CE5E1EA386","8DB5D18D-1CD2-4FEC-8D3B-AC3B6BED04E3","B66EACED-27FF-40A6-ABE8-8271E0DC33AC"]','["8616B122-DF73-40D8-824C-8D61863018EB"]','2026-11-02 16:00:00.000');
INSERT INTO dayRecord VALUES('2026-11-03','["3FBAEB14-CACF-42F6-9CDB-4228B742A792","B66EACED-27FF-40A6-ABE8-8271E0DC33AC","D4FA6550-C1C0-423C-AD42-03CBCB0E0278"]','[]','2026-11-03 17:00:00.000');
CREATE TABLE dayReflection (
    localDay    TEXT PRIMARY KEY NOT NULL,
    level       INTEGER CHECK (level IS NULL OR (typeof(level) = 'integer' AND level BETWEEN 1 AND 5)),
    bestItemId  TEXT,
    updatedAt   DATETIME NOT NULL
);
INSERT INTO dayReflection VALUES('2026-11-02',4,'A50E24C5-BBCD-4BF5-828B-C4CE5E1EA386','2026-11-02 14:45:00.000');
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
CREATE TRIGGER dayRecord_no_delete BEFORE DELETE ON dayRecord
BEGIN SELECT RAISE(ABORT, 'a day record is never deleted'); END;
CREATE TRIGGER dayReflection_no_delete BEFORE DELETE ON dayReflection
BEGIN SELECT RAISE(ABORT, 'a day reflection is never deleted'); END;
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

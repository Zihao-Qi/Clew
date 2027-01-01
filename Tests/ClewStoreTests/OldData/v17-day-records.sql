-- v17-day-records, as Clew v1.16.0 wrote it (scripts/make-old-data.sh). Never edit.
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
INSERT INTO item VALUES('A98085DF-E39A-4E99-A6D1-567E9B6CB267','habit','Stretch',NULL,NULL,NULL,'{"type":"daily","v":1}','{"type":"none","v":1}','active',NULL,1.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed','{"hour":18,"minute":0,"minutes":30}',0);
INSERT INTO item VALUES('A28AAE2B-7F91-4AAB-BBCC-1446738E6BB5','habit','Gym',NULL,NULL,NULL,'{"days":[1,4],"type":"weekdays","v":1}','{"type":"none","v":1}','active',NULL,2.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('E978963F-C107-4CBD-9295-3D1A47A67DDB','goal','Read 30 pages',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"target":30,"type":"counter","v":1}','active',NULL,3.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('13FB5A51-8FFA-43C2-893C-69DB986BA572','goal','Short round',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"target":2,"type":"counter","v":1}','active',NULL,4.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('5D196F10-8D12-4D33-B712-C1D3CCF2CDAD','once','Pay rent',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',5.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('4BF091F9-42D4-4D40-BDFF-DA57D58A54BD','once','Call Anna',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,19.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-03 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('8289D2CF-ADAE-4556-A2CE-BDAB383C216A','once','Write the intro',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',7.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:45:00.000',NULL,'typed',NULL,1);
INSERT INTO item VALUES('F0004F07-51BF-479F-9EC0-EC8E363D9F46','once','Prepare the talk',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',8.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('6E9E215D-A64B-4F96-89B2-01EB6197D640','once','Learn piano',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,9.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('0F354759-C0C1-4A5B-95A8-00F4C9CC3EAA','link','A page about birds','https://example.com/birds',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,10.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'fetched',NULL,0);
INSERT INTO item VALUES('F19E8A3B-B0E3-43DE-A9CA-EAF8C5E77520','link','example.com/team/plan-b','https://example.com/team/plan-b',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,11.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('9E5BDBA0-BD67-4788-8F09-52D7F4E8D651','link','Fish, for the aquarium','https://example.com/fish',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,12.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('7C68C9FF-503E-4E79-A79F-5E6A920D4F91','once','An old idea',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,13.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000','2026-11-02 14:00:00.000','typed',NULL,0);
INSERT INTO item VALUES('D6AB59BF-FAD3-4798-86A5-525DCF69F4B3','link','How bridges stand','https://www.youtube.com/watch?v=aaaaaaaaaaa',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,14.0,'extension.youtube','aaaaaaaaaaa','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL,0);
INSERT INTO item VALUES('DF0FC90E-54CB-4909-900B-00F37A7EBB11','link','Bread in a day','https://www.youtube.com/watch?v=bbbbbbbbbbb',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,15.0,'extension.youtube','bbbbbbbbbbb','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL,0);
INSERT INTO item VALUES('78944741-4782-42AE-9CA6-49F461A9F4B7','link','A post to read','https://x.com/i/status/1000000000000000001',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,16.0,'extension.x','1000000000000000001','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL,0);
INSERT INTO item VALUES('8C01AC85-1B81-4040-BD34-6CEBE443FA6D','once','Book the train',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,17.0,'user',NULL,'2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('7ABA2B83-7722-40BC-B429-D0E67508E063','link','A long read','https://example.com/long-read',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,18.0,'extension.articles','example.com/long-read','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL,0);
CREATE TABLE plan (
    id        TEXT PRIMARY KEY NOT NULL,
    itemId    TEXT NOT NULL REFERENCES item(id),
    localDay  TEXT NOT NULL,
    at        DATETIME NOT NULL,
    source    TEXT NOT NULL,
    voidedAt  DATETIME
, todaySortKey REAL);
INSERT INTO "plan" VALUES('5DB6F3EA-C279-4229-9BDA-E5DB15B7EF2D','E978963F-C107-4CBD-9295-3D1A47A67DDB','2026-11-02','2026-11-02 14:00:00.000','user',NULL,3.0);
INSERT INTO "plan" VALUES('9347A3ED-8CA1-432D-9B27-8D0CAFB2DAF0','13FB5A51-8FFA-43C2-893C-69DB986BA572','2026-11-02','2026-11-02 14:00:00.000','user',NULL,4.0);
INSERT INTO "plan" VALUES('A1F559FF-E84B-4765-84F6-4E9A193B198B','E978963F-C107-4CBD-9295-3D1A47A67DDB','2026-11-03','2026-11-03 14:00:00.000','user',NULL,9.0);
INSERT INTO "plan" VALUES('4678B594-7E20-44B0-B00D-A58C1375150B','4BF091F9-42D4-4D40-BDFF-DA57D58A54BD','2026-11-05','2026-11-03 14:00:00.000','user',NULL,NULL);
CREATE TABLE goalRound (
    id         TEXT PRIMARY KEY NOT NULL,
    itemId     TEXT NOT NULL REFERENCES item(id),
    startedAt  DATETIME NOT NULL,
    localDay   TEXT NOT NULL,
    target     INTEGER NOT NULL CHECK (target >= 1),
    source     TEXT NOT NULL,
    voidedAt   DATETIME
);
INSERT INTO goalRound VALUES('588D1881-7980-449C-AECB-2AC065034A26','13FB5A51-8FFA-43C2-893C-69DB986BA572','2026-11-02 14:41:00.000','2026-11-02',2,'user',NULL);
CREATE TABLE reminder (
    id         TEXT PRIMARY KEY NOT NULL,
    itemId     TEXT NOT NULL REFERENCES item(id),
    hour       INTEGER NOT NULL CHECK (hour BETWEEN 0 AND 23),
    minute     INTEGER NOT NULL CHECK (minute BETWEEN 0 AND 59),
    enabled    BOOLEAN NOT NULL,
    updatedAt  DATETIME NOT NULL,
    deletedAt  DATETIME
, day TEXT);
INSERT INTO reminder VALUES('E75957ED-C9D9-42E2-81D2-9A8022CE3E44','A98085DF-E39A-4E99-A6D1-567E9B6CB267',9,30,1,'2026-11-02 14:00:00.000',NULL,NULL);
INSERT INTO reminder VALUES('6FE6224E-4340-493D-BBAE-621CCBAD72D5','5D196F10-8D12-4D33-B712-C1D3CCF2CDAD',20,15,1,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL);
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
INSERT INTO checkIn VALUES('0D2DA60B-61F2-4F0A-B87E-4A8F45ED0EE2','5D196F10-8D12-4D33-B712-C1D3CCF2CDAD','2026-11-02','2026-11-02 14:30:00.000','America/New_York',1,5,'2026-11-02 14:30:00.000','user',NULL,NULL);
INSERT INTO checkIn VALUES('D07A11B5-8E4C-40EB-BDDE-19AADC56C7E6','A28AAE2B-7F91-4AAB-BBCC-1446738E6BB5','2026-11-02','2026-11-02 14:30:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('B2F02CB4-1174-4001-8446-FCB1409F1826','4BF091F9-42D4-4D40-BDFF-DA57D58A54BD','2026-11-02','2026-11-02 14:30:00.000','America/New_York',1,NULL,NULL,'user','2026-11-02 14:40:00.000','undo');
INSERT INTO checkIn VALUES('550995F9-3EE8-4B32-B31B-A0741A699A44','E978963F-C107-4CBD-9295-3D1A47A67DDB','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('3418BB98-B579-4367-AB8A-71588E291FC0','E978963F-C107-4CBD-9295-3D1A47A67DDB','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('B0A054C6-ACDC-4A6C-B7BE-4940A13C0B8C','E978963F-C107-4CBD-9295-3D1A47A67DDB','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('D741D094-EDD2-4CFA-979C-17714805A769','13FB5A51-8FFA-43C2-893C-69DB986BA572','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('2334E404-28FA-4DC5-96D8-0B30E61AB9A0','13FB5A51-8FFA-43C2-893C-69DB986BA572','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('A2566280-EC0C-44D3-8F83-1D29CB1B8598','13FB5A51-8FFA-43C2-893C-69DB986BA572','2026-11-02','2026-11-02 14:42:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('46BCD068-284D-4287-9CCA-99C8C0A669AD','8289D2CF-ADAE-4556-A2CE-BDAB383C216A','2026-11-02','2026-11-02 16:00:00.000','America/New_York',1,NULL,NULL,'timeline',NULL,NULL);
INSERT INTO checkIn VALUES('5C827167-4544-480C-97B5-B7FDBF292119','A98085DF-E39A-4E99-A6D1-567E9B6CB267','2026-11-03','2026-11-03 14:00:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('96B2CE86-4EC8-4C52-B974-C303D00B6DAE','A98085DF-E39A-4E99-A6D1-567E9B6CB267','2026-11-02','2026-11-03 14:00:00.000','America/New_York',1,NULL,NULL,'addedLater',NULL,NULL);
CREATE TABLE watchProgress (
    itemId      TEXT PRIMARY KEY NOT NULL REFERENCES item(id),
    fraction    REAL NOT NULL CHECK (fraction BETWEEN 0 AND 1),
    observedAt  DATETIME NOT NULL,
    source      TEXT NOT NULL
);
INSERT INTO watchProgress VALUES('D6AB59BF-FAD3-4798-86A5-525DCF69F4B3',0.4000000000000000222,'2026-11-02 14:45:00.000','extension.youtube');
CREATE TABLE focusSession (
    id        TEXT PRIMARY KEY NOT NULL,
    itemId    TEXT NOT NULL REFERENCES item(id),
    localDay  TEXT NOT NULL,
    at        DATETIME NOT NULL,
    minutes   INTEGER NOT NULL CHECK (minutes BETWEEN 1 AND 720),
    kind      TEXT NOT NULL CHECK (kind IN ('timer', 'manual')),
    voidedAt  DATETIME
);
INSERT INTO focusSession VALUES('855C8134-D4F8-4E5E-8580-6488C2E6C678','5D196F10-8D12-4D33-B712-C1D3CCF2CDAD','2026-11-02','2026-11-02 14:42:00.000',25,'manual',NULL);
INSERT INTO focusSession VALUES('F675F91C-2A78-4B91-8465-54F1C4FFB2B7','5D196F10-8D12-4D33-B712-C1D3CCF2CDAD','2026-11-02','2026-11-02 14:45:00.000',90,'manual','2026-11-02 14:45:00.000');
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
INSERT INTO timeBlock VALUES('3D7587D4-FF0F-45D6-A0E8-BE4CA5D19550','8289D2CF-ADAE-4556-A2CE-BDAB383C216A','2026-11-02','2026-11-02 15:00:00.000',45,'2026-11-02 14:00:00.000','2026-11-02 16:00:00.000','2026-11-02 16:00:00.000','46BCD068-284D-4287-9CCA-99C8C0A669AD',NULL,NULL,'hand',NULL,NULL,NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('B155DB85-FC5C-4E7D-91AD-D4D41A4519FE','A98085DF-E39A-4E99-A6D1-567E9B6CB267','2026-11-02','2026-11-02 23:00:00.000',30,'2026-11-02 16:00:00.000','2026-11-03 14:00:00.000','2026-11-03 14:00:00.000',NULL,NULL,NULL,'slot',NULL,NULL,NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('0CFA59B2-A380-4A0B-80E5-7E7FE1B6B869','A98085DF-E39A-4E99-A6D1-567E9B6CB267','2026-11-03','2026-11-03 23:00:00.000',30,'2026-11-03 14:00:00.000','2026-11-03 14:00:00.000',NULL,NULL,NULL,NULL,'slot',NULL,NULL,NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('E25D681F-4E1F-4279-8038-FD92986EC1ED','F0004F07-51BF-479F-9EC0-EC8E363D9F46','2026-11-03','2026-11-03 20:00:00.000',30,'2026-11-03 14:00:00.000','2026-11-03 14:00:00.000',NULL,NULL,NULL,NULL,'hand',NULL,NULL,NULL,'D3D23C99-4901-4291-9660-6BB5C54646DE',NULL);
INSERT INTO timeBlock VALUES('7DEF5E62-F487-4EBC-A0CC-C5DC2995409D','4BF091F9-42D4-4D40-BDFF-DA57D58A54BD','2026-11-05','2026-11-05 19:00:00.000',30,'2026-11-03 14:00:00.000','2026-11-03 14:00:00.000',NULL,NULL,NULL,NULL,'hand',NULL,NULL,NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('6C6144B6-CF7C-4EAC-928D-8D756A51FED6','E978963F-C107-4CBD-9295-3D1A47A67DDB','2026-11-03','2026-11-04 02:00:00.000',60,'2026-11-03 17:00:00.000','2026-11-03 17:00:00.000',NULL,NULL,NULL,NULL,'hand',NULL,NULL,NULL,NULL,NULL);
CREATE TABLE step (
    id         TEXT PRIMARY KEY NOT NULL,
    taskId     TEXT NOT NULL REFERENCES item(id),
    title      TEXT NOT NULL,
    sortKey    REAL NOT NULL,
    createdAt  DATETIME NOT NULL,
    updatedAt  DATETIME NOT NULL,
    deletedAt  DATETIME
);
INSERT INTO step VALUES('B52494B8-D674-4845-89AC-BE7797367B3C','F0004F07-51BF-479F-9EC0-EC8E363D9F46','Outline',1.0,'2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL);
INSERT INTO step VALUES('D3D23C99-4901-4291-9660-6BB5C54646DE','F0004F07-51BF-479F-9EC0-EC8E363D9F46','First draft',2.0,'2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL);
INSERT INTO step VALUES('93F2E109-E252-4BAD-BA60-2D619BE02323','F0004F07-51BF-479F-9EC0-EC8E363D9F46','A step too many',3.0,'2026-11-02 14:45:00.000','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000');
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
INSERT INTO stepTick VALUES('50A88C35-4C48-471C-A6B9-44A381D8C7C3','B52494B8-D674-4845-89AC-BE7797367B3C','F0004F07-51BF-479F-9EC0-EC8E363D9F46','2026-11-02','2026-11-02 14:45:00.000','user',NULL,NULL);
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
INSERT INTO quickNote VALUES('541E71E8-8D9B-4361-8759-1DE1C5029D22','Ask about the window','2026-11-02 14:45:00.000','8289D2CF-ADAE-4556-A2CE-BDAB383C216A','Write the intro',NULL,NULL,NULL,'2026-11-02 14:45:00.000',NULL);
INSERT INTO quickNote VALUES('20495FAB-1965-4065-B3F4-23AB7EB77CEE','Buy stamps','2026-11-02 14:45:00.000',NULL,NULL,'2026-11-02 14:45:00.000',NULL,NULL,'2026-11-02 14:45:00.000',NULL);
INSERT INTO quickNote VALUES('64C72231-1D15-46D8-80FF-B4AD8730B64C','Never mind','2026-11-02 14:45:00.000',NULL,NULL,NULL,NULL,NULL,'2026-11-02 14:45:00.000','2026-11-02 14:45:00.000');
INSERT INTO quickNote VALUES('16325349-561D-40C9-ABEE-C73A87AABBF9','Book the train','2026-11-02 14:45:00.000',NULL,NULL,'2026-11-02 14:45:00.000','8C01AC85-1B81-4040-BD34-6CEBE443FA6D','later','2026-11-02 14:45:00.000',NULL);
CREATE TABLE dayRecord (
    localDay     TEXT PRIMARY KEY NOT NULL,
    itemIds      TEXT NOT NULL,
    priorityIds  TEXT NOT NULL,
    updatedAt    DATETIME NOT NULL
);
INSERT INTO dayRecord VALUES('2026-11-02','["8289D2CF-ADAE-4556-A2CE-BDAB383C216A","A98085DF-E39A-4E99-A6D1-567E9B6CB267","A28AAE2B-7F91-4AAB-BBCC-1446738E6BB5","E978963F-C107-4CBD-9295-3D1A47A67DDB","13FB5A51-8FFA-43C2-893C-69DB986BA572","5D196F10-8D12-4D33-B712-C1D3CCF2CDAD","4BF091F9-42D4-4D40-BDFF-DA57D58A54BD","F0004F07-51BF-479F-9EC0-EC8E363D9F46"]','["8289D2CF-ADAE-4556-A2CE-BDAB383C216A"]','2026-11-02 16:00:00.000');
INSERT INTO dayRecord VALUES('2026-11-03','["A98085DF-E39A-4E99-A6D1-567E9B6CB267","F0004F07-51BF-479F-9EC0-EC8E363D9F46","E978963F-C107-4CBD-9295-3D1A47A67DDB"]','[]','2026-11-03 17:00:00.000');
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

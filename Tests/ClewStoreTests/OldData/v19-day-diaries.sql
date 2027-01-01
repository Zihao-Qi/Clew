-- v19-day-diaries, as Clew v1.20.0 wrote it (scripts/make-old-data.sh). Never edit.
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
INSERT INTO grdb_migrations VALUES('v19-day-diaries');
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
INSERT INTO item VALUES('A028E993-6F43-4401-9B9E-D6AA02741701','habit','Stretch',NULL,NULL,NULL,'{"type":"daily","v":1}','{"type":"none","v":1}','active',NULL,1.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed','{"hour":18,"minute":0,"minutes":30}',0);
INSERT INTO item VALUES('1318EC18-BBD9-41B8-AAFF-D92F34B2A741','habit','Gym',NULL,NULL,NULL,'{"days":[1,4],"type":"weekdays","v":1}','{"type":"none","v":1}','active',NULL,2.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('A863E883-604A-49A9-B104-ABA9D58B4F43','goal','Read 30 pages',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"target":30,"type":"counter","v":1}','active',NULL,3.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('DDCDA0B4-1381-4766-9B18-6CE8D5F7FF4C','goal','Short round',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"target":2,"type":"counter","v":1}','active',NULL,4.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('C8BC2A57-845E-46B0-A8BD-78938EE76C47','once','Pay rent',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',5.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('C83C7D0C-171C-4867-9072-FE6CD41EE193','once','Call Anna',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,19.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-03 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('2B10A9B3-F7C3-40DE-AFA1-72081CCFA589','once','Write the intro',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',7.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:45:00.000',NULL,'typed',NULL,1);
INSERT INTO item VALUES('7FBB2D3B-D3E5-42C2-8ED3-870B022F9AB5','once','Prepare the talk',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',8.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('1F9A9AB7-E622-4ED0-8EF2-3A50DAA17D1E','once','Learn piano',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,9.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('8CBF9C77-7B48-40B3-93CB-2B814DFBBA7A','link','A page about birds','https://example.com/birds',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,10.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'fetched',NULL,0);
INSERT INTO item VALUES('E31AD86D-2A39-451E-BE53-98F3198FA68A','link','example.com/team/plan-b','https://example.com/team/plan-b',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,11.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('9A5A674B-4015-45BA-9553-8BA4BF6CCAA7','link','Fish, for the aquarium','https://example.com/fish',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,12.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('6F0B353E-C529-456E-83C6-B716D282B08E','once','An old idea',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,13.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000','2026-11-02 14:00:00.000','typed',NULL,0);
INSERT INTO item VALUES('F6CAF243-5B38-4250-BF29-9E5DD17E2FD7','link','How bridges stand','https://www.youtube.com/watch?v=aaaaaaaaaaa',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,14.0,'extension.youtube','aaaaaaaaaaa','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL,0);
INSERT INTO item VALUES('0569EFF3-8C0F-4605-B5F7-1D7BCE2BB5E8','link','Bread in a day','https://www.youtube.com/watch?v=bbbbbbbbbbb',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,15.0,'extension.youtube','bbbbbbbbbbb','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL,0);
INSERT INTO item VALUES('7D3E9584-A2D9-428B-9EC5-AA4BEC9A1F45','link','A post to read','https://x.com/i/status/1000000000000000001',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,16.0,'extension.x','1000000000000000001','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL,0);
INSERT INTO item VALUES('29183E7C-5FD4-4399-8870-2F1EB9373E02','once','Book the train',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,17.0,'user',NULL,'2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'typed',NULL,0);
INSERT INTO item VALUES('4BBE565E-4393-4201-9424-C6459DA47D20','link','A long read','https://example.com/long-read',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,18.0,'extension.articles','example.com/long-read','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL,0);
CREATE TABLE plan (
    id        TEXT PRIMARY KEY NOT NULL,
    itemId    TEXT NOT NULL REFERENCES item(id),
    localDay  TEXT NOT NULL,
    at        DATETIME NOT NULL,
    source    TEXT NOT NULL,
    voidedAt  DATETIME
, todaySortKey REAL);
INSERT INTO "plan" VALUES('F7D335C3-C6CC-4CC1-99C8-30345AF0EE16','A863E883-604A-49A9-B104-ABA9D58B4F43','2026-11-02','2026-11-02 14:00:00.000','user',NULL,3.0);
INSERT INTO "plan" VALUES('F3FA0FD0-FBEE-4457-8FA4-89EDFDA4062F','DDCDA0B4-1381-4766-9B18-6CE8D5F7FF4C','2026-11-02','2026-11-02 14:00:00.000','user',NULL,4.0);
INSERT INTO "plan" VALUES('0FE06D3B-965F-4A7F-949C-B98C91497606','A863E883-604A-49A9-B104-ABA9D58B4F43','2026-11-03','2026-11-03 14:00:00.000','user',NULL,9.0);
INSERT INTO "plan" VALUES('15BE537B-9142-417E-A3BD-E9B71436E61B','C83C7D0C-171C-4867-9072-FE6CD41EE193','2026-11-05','2026-11-03 14:00:00.000','user',NULL,NULL);
CREATE TABLE goalRound (
    id         TEXT PRIMARY KEY NOT NULL,
    itemId     TEXT NOT NULL REFERENCES item(id),
    startedAt  DATETIME NOT NULL,
    localDay   TEXT NOT NULL,
    target     INTEGER NOT NULL CHECK (target >= 1),
    source     TEXT NOT NULL,
    voidedAt   DATETIME
);
INSERT INTO goalRound VALUES('22997845-2831-4556-B979-E8191C0DEF9D','DDCDA0B4-1381-4766-9B18-6CE8D5F7FF4C','2026-11-02 14:41:00.000','2026-11-02',2,'user',NULL);
CREATE TABLE reminder (
    id         TEXT PRIMARY KEY NOT NULL,
    itemId     TEXT NOT NULL REFERENCES item(id),
    hour       INTEGER NOT NULL CHECK (hour BETWEEN 0 AND 23),
    minute     INTEGER NOT NULL CHECK (minute BETWEEN 0 AND 59),
    enabled    BOOLEAN NOT NULL,
    updatedAt  DATETIME NOT NULL,
    deletedAt  DATETIME
, day TEXT);
INSERT INTO reminder VALUES('F0E3ECDF-37F8-46EF-A3AB-22C0C7E7A834','A028E993-6F43-4401-9B9E-D6AA02741701',9,30,1,'2026-11-02 14:00:00.000',NULL,NULL);
INSERT INTO reminder VALUES('817DEEE4-87F6-4338-95B9-F8DCCC01761E','C8BC2A57-845E-46B0-A8BD-78938EE76C47',20,15,1,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL);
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
INSERT INTO checkIn VALUES('0E6457AA-DA04-4AC9-AF0A-BE8B21E93C94','C8BC2A57-845E-46B0-A8BD-78938EE76C47','2026-11-02','2026-11-02 14:30:00.000','America/New_York',1,5,'2026-11-02 14:30:00.000','user',NULL,NULL);
INSERT INTO checkIn VALUES('8B9E65A0-E98D-40A9-9003-16CDABFA66A2','1318EC18-BBD9-41B8-AAFF-D92F34B2A741','2026-11-02','2026-11-02 14:30:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('C54021D3-114A-4B6B-AC21-792A777AE60C','C83C7D0C-171C-4867-9072-FE6CD41EE193','2026-11-02','2026-11-02 14:30:00.000','America/New_York',1,NULL,NULL,'user','2026-11-02 14:40:00.000','undo');
INSERT INTO checkIn VALUES('B1088EBC-5913-4CC6-9F00-13D04E55C070','A863E883-604A-49A9-B104-ABA9D58B4F43','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('459E5EB3-1277-48B4-9F71-71FBE7B16EDE','A863E883-604A-49A9-B104-ABA9D58B4F43','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('35BF88F1-5CFF-466F-B155-53708E8FBFEE','A863E883-604A-49A9-B104-ABA9D58B4F43','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('CDE11279-B3A1-4F40-A408-82514E871837','DDCDA0B4-1381-4766-9B18-6CE8D5F7FF4C','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('BC20FEE1-6927-4A44-815B-7F79349EFE75','DDCDA0B4-1381-4766-9B18-6CE8D5F7FF4C','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('7A612FFA-DFEE-4560-A635-C8C049CE26FC','DDCDA0B4-1381-4766-9B18-6CE8D5F7FF4C','2026-11-02','2026-11-02 14:42:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('DC58E7B2-DFEC-4FE7-B2D1-DACC2456F12D','2B10A9B3-F7C3-40DE-AFA1-72081CCFA589','2026-11-02','2026-11-02 16:00:00.000','America/New_York',1,NULL,NULL,'timeline',NULL,NULL);
INSERT INTO checkIn VALUES('DA3C7B98-88CB-4630-AC25-6EFF72BE7CBE','A028E993-6F43-4401-9B9E-D6AA02741701','2026-11-03','2026-11-03 14:00:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('6811A789-BA31-4974-82DA-D56EAFF9542F','A028E993-6F43-4401-9B9E-D6AA02741701','2026-11-02','2026-11-03 14:00:00.000','America/New_York',1,NULL,NULL,'addedLater',NULL,NULL);
CREATE TABLE watchProgress (
    itemId      TEXT PRIMARY KEY NOT NULL REFERENCES item(id),
    fraction    REAL NOT NULL CHECK (fraction BETWEEN 0 AND 1),
    observedAt  DATETIME NOT NULL,
    source      TEXT NOT NULL
);
INSERT INTO watchProgress VALUES('F6CAF243-5B38-4250-BF29-9E5DD17E2FD7',0.4000000000000000222,'2026-11-02 14:45:00.000','extension.youtube');
CREATE TABLE focusSession (
    id        TEXT PRIMARY KEY NOT NULL,
    itemId    TEXT NOT NULL REFERENCES item(id),
    localDay  TEXT NOT NULL,
    at        DATETIME NOT NULL,
    minutes   INTEGER NOT NULL CHECK (minutes BETWEEN 1 AND 720),
    kind      TEXT NOT NULL CHECK (kind IN ('timer', 'manual')),
    voidedAt  DATETIME
);
INSERT INTO focusSession VALUES('094906BF-E08F-4E51-8DE4-9E623DB42AB0','C8BC2A57-845E-46B0-A8BD-78938EE76C47','2026-11-02','2026-11-02 14:42:00.000',25,'manual',NULL);
INSERT INTO focusSession VALUES('42B43FEA-8698-48F1-8C29-B0E8BFC18EC8','C8BC2A57-845E-46B0-A8BD-78938EE76C47','2026-11-02','2026-11-02 14:45:00.000',90,'manual','2026-11-02 14:45:00.000');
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
INSERT INTO timeBlock VALUES('40333687-275D-4028-8D6F-6D9510B8D193','2B10A9B3-F7C3-40DE-AFA1-72081CCFA589','2026-11-02','2026-11-02 15:00:00.000',45,'2026-11-02 14:00:00.000','2026-11-02 16:00:00.000','2026-11-02 16:00:00.000','DC58E7B2-DFEC-4FE7-B2D1-DACC2456F12D',NULL,NULL,'hand',NULL,NULL,NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('731C96A2-98A5-43D4-9D85-855223570E06','A028E993-6F43-4401-9B9E-D6AA02741701','2026-11-02','2026-11-02 23:00:00.000',30,'2026-11-02 16:00:00.000','2026-11-03 14:00:00.000','2026-11-03 14:00:00.000',NULL,NULL,NULL,'slot',NULL,NULL,NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('E63B5D5C-4164-4890-BEEF-59624B0F96D7','A028E993-6F43-4401-9B9E-D6AA02741701','2026-11-03','2026-11-03 23:00:00.000',30,'2026-11-03 14:00:00.000','2026-11-03 14:00:00.000',NULL,NULL,NULL,NULL,'slot',NULL,NULL,NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('C3317ADC-3C01-47DA-98D0-A0E1E87E2060','7FBB2D3B-D3E5-42C2-8ED3-870B022F9AB5','2026-11-03','2026-11-03 20:00:00.000',30,'2026-11-03 14:00:00.000','2026-11-03 14:00:00.000',NULL,NULL,NULL,NULL,'hand',NULL,NULL,NULL,'FFF6306A-358D-48C1-A3E0-CE3CBF9C5FE4',NULL);
INSERT INTO timeBlock VALUES('8D632649-BCCE-4A20-B2A7-50A5C4812526','C83C7D0C-171C-4867-9072-FE6CD41EE193','2026-11-05','2026-11-05 19:00:00.000',30,'2026-11-03 14:00:00.000','2026-11-03 14:00:00.000',NULL,NULL,NULL,NULL,'hand',NULL,NULL,NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('884C0322-4CD5-462D-B102-E686EA40FE01','A863E883-604A-49A9-B104-ABA9D58B4F43','2026-11-03','2026-11-04 02:00:00.000',60,'2026-11-03 17:00:00.000','2026-11-03 17:00:00.000',NULL,NULL,NULL,NULL,'hand',NULL,NULL,NULL,NULL,NULL);
CREATE TABLE step (
    id         TEXT PRIMARY KEY NOT NULL,
    taskId     TEXT NOT NULL REFERENCES item(id),
    title      TEXT NOT NULL,
    sortKey    REAL NOT NULL,
    createdAt  DATETIME NOT NULL,
    updatedAt  DATETIME NOT NULL,
    deletedAt  DATETIME
);
INSERT INTO step VALUES('29F31815-09E4-439D-854D-0D3F006A2C6A','7FBB2D3B-D3E5-42C2-8ED3-870B022F9AB5','Outline',1.0,'2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL);
INSERT INTO step VALUES('FFF6306A-358D-48C1-A3E0-CE3CBF9C5FE4','7FBB2D3B-D3E5-42C2-8ED3-870B022F9AB5','First draft',2.0,'2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL);
INSERT INTO step VALUES('AC1CFD20-B379-4573-854D-AB870C87680E','7FBB2D3B-D3E5-42C2-8ED3-870B022F9AB5','A step too many',3.0,'2026-11-02 14:45:00.000','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000');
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
INSERT INTO stepTick VALUES('49289E84-2B9F-46C4-99F6-F48597DDECF8','29F31815-09E4-439D-854D-0D3F006A2C6A','7FBB2D3B-D3E5-42C2-8ED3-870B022F9AB5','2026-11-02','2026-11-02 14:45:00.000','user',NULL,NULL);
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
INSERT INTO quickNote VALUES('ECFA1B99-447F-49DC-A42C-FC0E9A1D8E05','Ask about the window','2026-11-02 14:45:00.000','2B10A9B3-F7C3-40DE-AFA1-72081CCFA589','Write the intro',NULL,NULL,NULL,'2026-11-02 14:45:00.000',NULL);
INSERT INTO quickNote VALUES('D5FBBD6B-8824-4C9F-AFFB-E8F42A7E97EC','Buy stamps','2026-11-02 14:45:00.000',NULL,NULL,'2026-11-02 14:45:00.000',NULL,NULL,'2026-11-02 14:45:00.000',NULL);
INSERT INTO quickNote VALUES('E89ED02E-67B8-4F19-833D-3615CE6791FA','Never mind','2026-11-02 14:45:00.000',NULL,NULL,NULL,NULL,NULL,'2026-11-02 14:45:00.000','2026-11-02 14:45:00.000');
INSERT INTO quickNote VALUES('D9FB62F9-E7FA-422C-B388-09FA0FEC709C','Book the train','2026-11-02 14:45:00.000',NULL,NULL,'2026-11-02 14:45:00.000','29183E7C-5FD4-4399-8870-2F1EB9373E02','later','2026-11-02 14:45:00.000',NULL);
CREATE TABLE dayRecord (
    localDay     TEXT PRIMARY KEY NOT NULL,
    itemIds      TEXT NOT NULL,
    priorityIds  TEXT NOT NULL,
    updatedAt    DATETIME NOT NULL
);
INSERT INTO dayRecord VALUES('2026-11-02','["2B10A9B3-F7C3-40DE-AFA1-72081CCFA589","A028E993-6F43-4401-9B9E-D6AA02741701","1318EC18-BBD9-41B8-AAFF-D92F34B2A741","A863E883-604A-49A9-B104-ABA9D58B4F43","DDCDA0B4-1381-4766-9B18-6CE8D5F7FF4C","C8BC2A57-845E-46B0-A8BD-78938EE76C47","C83C7D0C-171C-4867-9072-FE6CD41EE193","7FBB2D3B-D3E5-42C2-8ED3-870B022F9AB5"]','["2B10A9B3-F7C3-40DE-AFA1-72081CCFA589"]','2026-11-02 16:00:00.000');
INSERT INTO dayRecord VALUES('2026-11-03','["A028E993-6F43-4401-9B9E-D6AA02741701","7FBB2D3B-D3E5-42C2-8ED3-870B022F9AB5","A863E883-604A-49A9-B104-ABA9D58B4F43"]','[]','2026-11-03 17:00:00.000');
CREATE TABLE dayReflection (
    localDay    TEXT PRIMARY KEY NOT NULL,
    level       INTEGER CHECK (level IS NULL OR (typeof(level) = 'integer' AND level BETWEEN 1 AND 5)),
    bestItemId  TEXT,
    updatedAt   DATETIME NOT NULL
);
INSERT INTO dayReflection VALUES('2026-11-02',4,'C8BC2A57-845E-46B0-A8BD-78938EE76C47','2026-11-02 14:45:00.000');
CREATE TABLE dayDiary (
    localDay    TEXT PRIMARY KEY NOT NULL,
    text        TEXT NOT NULL,
    updatedAt   DATETIME NOT NULL
);
INSERT INTO dayDiary VALUES('2026-11-02','A good start.','2026-11-02 14:45:00.000');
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
CREATE TRIGGER dayDiary_no_delete BEFORE DELETE ON dayDiary
BEGIN SELECT RAISE(ABORT, 'a day diary is never deleted'); END;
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

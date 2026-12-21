USING Progress.Lang.AppError.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.BoekhoudZip:
    DEFINE PRIVATE VARIABLE iCount AS INTEGER NO-UNDO.
    DEFINE PRIVATE VARIABLE iFilesSize AS INTEGER NO-UNDO.
    DEFINE PRIVATE VARIABLE iDirectorySize AS INTEGER NO-UNDO.
    DEFINE PRIVATE VARIABLE iXor AS INTEGER EXTENT 256 NO-UNDO.
    DEFINE PRIVATE VARIABLE iCrcTable AS INT64 EXTENT 256 NO-UNDO.

    DEFINE PRIVATE TEMP-TABLE ttEntry NO-UNDO
        FIELD volgorde AS INTEGER
        FIELD naam AS CHARACTER
        FIELD inhoud AS BLOB
        FIELD lengte AS INTEGER
        FIELD crc AS INT64
        INDEX idx IS PRIMARY UNIQUE volgorde.

    CONSTRUCTOR PUBLIC BoekhoudZip():
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE j AS INTEGER NO-UNDO.
        DEFINE VARIABLE k AS INTEGER NO-UNDO.
        DEFINE VARIABLE n AS INTEGER NO-UNDO.
        DEFINE VARIABLE iCrc AS INT64 NO-UNDO.

        DO i = 0 TO 15:
            DO j = 0 TO 15:
                DO k = 1 TO 4:
                    n = INTEGER(EXP(2, k - 1)).
                    IF GET-BITS(i, k, 1) NE GET-BITS(j, k, 1) THEN
                        iXor[i * 16 + j + 1] = iXor[i * 16 + j + 1] + n.
                END.
            END.
        END.
        DO i = 0 TO 255:
            iCrc = i.
            DO j = 1 TO 8:
                IF iCrc EQ 2 * INT64(TRUNCATE(iCrc / 2, 0)) THEN iCrc = INT64(TRUNCATE(iCrc / 2, 0)).
                ELSE iCrc = Xor32(INT64(TRUNCATE(iCrc / 2, 0)), 3988292384).
            END.
            iCrcTable[i + 1] = iCrc.
        END.
    END CONSTRUCTOR.

    METHOD PRIVATE INT64 Xor32(INPUT piLeft AS INT64, INPUT piRight AS INT64):
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE iLeftNext AS INT64 NO-UNDO.
        DEFINE VARIABLE iRightNext AS INT64 NO-UNDO.
        DEFINE VARIABLE iFactor AS INT64 NO-UNDO INITIAL 1.
        DEFINE VARIABLE iResult AS INT64 NO-UNDO.

        DO i = 1 TO 8:
            ASSIGN iLeftNext = INT64(TRUNCATE(piLeft / 16, 0))
                   iRightNext = INT64(TRUNCATE(piRight / 16, 0))
                   iResult = iResult + iFactor * iXor[(piLeft - 16 * iLeftNext) * 16
                       + (piRight - 16 * iRightNext) + 1]
                   iFactor = iFactor * 16
                   piLeft = iLeftNext
                   piRight = iRightNext.
        END.
        RETURN iResult.
    END METHOD.

    METHOD PRIVATE INT64 Crc32(INPUT pmData AS MEMPTR):
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE iByte AS INTEGER NO-UNDO.
        DEFINE VARIABLE iLow AS INTEGER NO-UNDO.
        DEFINE VARIABLE iHigh AS INT64 NO-UNDO.
        DEFINE VARIABLE iCrc AS INT64 NO-UNDO INITIAL 4294967295.

        DO i = 1 TO GET-SIZE(pmData):
            ASSIGN iHigh = INT64(TRUNCATE(iCrc / 256, 0))
                   iLow = INTEGER(iCrc - iHigh * 256)
                   iByte = GET-BYTE(pmData, i)
                   iLow = 16 * iXor[INTEGER(TRUNCATE(iLow / 16, 0)) * 16
                       + INTEGER(TRUNCATE(iByte / 16, 0)) + 1]
                       + iXor[(iLow MODULO 16) * 16 + (iByte MODULO 16) + 1]
                   iCrc = Xor32(iHigh, iCrcTable[iLow + 1]).
        END.
        RETURN 4294967295 - iCrc.
    END METHOD.

    METHOD PUBLIC VOID Add(INPUT pcName AS CHARACTER, INPUT pmData AS MEMPTR):
        DEFINE VARIABLE iLength AS INTEGER NO-UNDO.
        iLength = GET-SIZE(pmData).
        IF iCount GE 1000 OR iFilesSize + iLength GT 33554432 THEN
            UNDO, THROW NEW AppError("De export is te groot. Kies een kortere periode.":u, 400).
        iCount = iCount + 1.
        CREATE ttEntry.
        ASSIGN ttEntry.volgorde = iCount
               ttEntry.naam = pcName
               ttEntry.lengte = iLength
               ttEntry.crc = Crc32(pmData)
               iFilesSize = iFilesSize + 30 + LENGTH(pcName) + iLength
               iDirectorySize = iDirectorySize + 46 + LENGTH(pcName).
        COPY-LOB FROM pmData TO ttEntry.inhoud NO-CONVERT.
    END METHOD.

    METHOD PUBLIC VOID Finish(OUTPUT pmZip AS MEMPTR):
        DEFINE VARIABLE mData AS MEMPTR NO-UNDO.
        DEFINE VARIABLE iFile AS INTEGER NO-UNDO INITIAL 1.
        DEFINE VARIABLE iDir AS INTEGER NO-UNDO.
        DEFINE VARIABLE iName AS INTEGER NO-UNDO.

        /* ZIP32, stored entries: local headers, central directory, end record. */
        SET-SIZE(pmZip) = iFilesSize + iDirectorySize + 22.
        SET-BYTE-ORDER(pmZip) = LITTLE-ENDIAN.
        iDir = iFilesSize + 1.
        FOR EACH ttEntry BY ttEntry.volgorde:
            iName = LENGTH(ttEntry.naam).
            ASSIGN
                PUT-UNSIGNED-LONG(pmZip, iFile) = 67324752
                PUT-SHORT(pmZip, iFile + 4) = 20
                PUT-LONG(pmZip, iFile + 6) = 0
                PUT-SHORT(pmZip, iFile + 10) = 0
                PUT-SHORT(pmZip, iFile + 12) = 33
                PUT-UNSIGNED-LONG(pmZip, iFile + 14) = ttEntry.crc
                PUT-LONG(pmZip, iFile + 18) = ttEntry.lengte
                PUT-LONG(pmZip, iFile + 22) = ttEntry.lengte
                PUT-SHORT(pmZip, iFile + 26) = iName
                PUT-SHORT(pmZip, iFile + 28) = 0
                PUT-STRING(pmZip, iFile + 30, iName) = ttEntry.naam
                PUT-UNSIGNED-LONG(pmZip, iDir) = 33639248
                PUT-SHORT(pmZip, iDir + 4) = 20
                PUT-SHORT(pmZip, iDir + 6) = 20
                PUT-LONG(pmZip, iDir + 8) = 0
                PUT-SHORT(pmZip, iDir + 12) = 0
                PUT-SHORT(pmZip, iDir + 14) = 33
                PUT-UNSIGNED-LONG(pmZip, iDir + 16) = ttEntry.crc
                PUT-LONG(pmZip, iDir + 20) = ttEntry.lengte
                PUT-LONG(pmZip, iDir + 24) = ttEntry.lengte
                PUT-SHORT(pmZip, iDir + 28) = iName
                PUT-LONG(pmZip, iDir + 30) = 0
                PUT-LONG(pmZip, iDir + 34) = 0
                PUT-LONG(pmZip, iDir + 38) = 0
                PUT-LONG(pmZip, iDir + 42) = iFile - 1
                PUT-STRING(pmZip, iDir + 46, iName) = ttEntry.naam.
            COPY-LOB FROM ttEntry.inhoud TO mData NO-CONVERT.
            PUT-BYTES(pmZip, iFile + 30 + iName) = mData.
            SET-SIZE(mData) = 0.
            ASSIGN iFile = iFile + 30 + iName + ttEntry.lengte
                   iDir = iDir + 46 + iName.
        END.
        ASSIGN
            PUT-UNSIGNED-LONG(pmZip, iDir) = 101010256
            PUT-LONG(pmZip, iDir + 4) = 0
            PUT-SHORT(pmZip, iDir + 8) = iCount
            PUT-SHORT(pmZip, iDir + 10) = iCount
            PUT-LONG(pmZip, iDir + 12) = iDirectorySize
            PUT-LONG(pmZip, iDir + 16) = iFilesSize
            PUT-SHORT(pmZip, iDir + 20) = 0.
        FINALLY:
            SET-SIZE(mData) = 0.
        END FINALLY.
    END METHOD.
END CLASS.

USING Progress.Lang.AppError.

BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE BUFFER bTable FOR _File.
DEFINE BUFFER bColumn FOR _Field.
DEFINE BUFFER bIndex FOR _Index.
DEFINE BUFFER bComponent FOR _Index-Field.

DEFINE VARIABLE cName AS CHARACTER NO-UNDO.
DEFINE VARIABLE cArticleFields AS CHARACTER NO-UNDO.
DEFINE VARIABLE cQuantityFields AS CHARACTER NO-UNDO.
DEFINE VARIABLE lArtikel AS LOGICAL NO-UNDO.
DEFINE VARIABLE iCandidates AS INTEGER NO-UNDO.

IF NOT SESSION:BATCH-MODE OR NUM-DBS NE 1 OR LDBNAME(1) NE "LunaNew":u OR DBPARAM(1) EQ ?
    OR LOOKUP("-H lhdc01":u, DBPARAM(1)) EQ 0 OR LOOKUP("-S 4500":u, DBPARAM(1)) EQ 0 THEN
    UNDO, THROW NEW AppError("LunaNew test lhdc01:4500 is vereist.":u).

IF NOT CAN-FIND(FIRST bTable WHERE bTable._Tbl-Type EQ "T":u AND bTable._File-Name EQ "artikel":u) THEN
    UNDO, THROW NEW AppError("Tabel artikel ontbreekt in het schema.":u).

FOR EACH bTable WHERE bTable._Tbl-Type EQ "T":u NO-LOCK
    BY (bTable._File-Name NE "artikel":u) BY bTable._File-Name:
    ASSIGN
        lArtikel = bTable._File-Name EQ "artikel":u
        cArticleFields = "":u
        cQuantityFields = "":u.
    FOR EACH bColumn WHERE bColumn._File-Recid EQ RECID(bTable) NO-LOCK BY bColumn._Field-Name:
        cName = LC(REPLACE(REPLACE(bColumn._Field-Name, "-":u, "":u), "_":u, "":u)).
        IF INDEX(cName, "artnr":u) GT 0 OR INDEX(cName, "artnum":u) GT 0 OR INDEX(cName, "artikelnr":u) GT 0
            OR INDEX(cName, "artikelnummer":u) GT 0 OR INDEX(cName, "artikelcode":u) GT 0
            OR INDEX(cName, "artcode":u) GT 0 OR INDEX(cName, "itemno":u) GT 0
            OR INDEX(cName, "itemnum":u) GT 0 OR INDEX(cName, "sku":u) GT 0 OR cName EQ "artikel":u THEN
            cArticleFields = cArticleFields + " ":u + bColumn._Field-Name + ":":u + bColumn._Data-Type.
        IF INDEX(cName, "stock":u) GT 0 OR INDEX(cName, "aantal":u) GT 0
            OR INDEX(cName, "voorraad":u) GT 0 OR cName BEGINS "res":u
            OR bColumn._Field-Name MATCHES "*-res":u OR bColumn._Field-Name MATCHES "*_res":u
            OR INDEX(cName, "reserv":u) GT 0 OR INDEX(cName, "winkel":u) GT 0
            OR INDEX(cName, "extern":u) GT 0 OR INDEX(cName, "qty":u) GT 0
            OR INDEX(cName, "quantity":u) GT 0 THEN
            cQuantityFields = cQuantityFields + " ":u + bColumn._Field-Name + ":":u + bColumn._Data-Type.
    END.

    IF NOT lArtikel AND (cArticleFields EQ "":u OR cQuantityFields EQ "":u) THEN NEXT.
    IF NOT lArtikel THEN iCandidates = iCandidates + 1.
    PUT UNFORMATTED "table=" bTable._File-Name
        " articleFields=[" TRIM(cArticleFields) "] quantityFields=[" TRIM(cQuantityFields) "]" SKIP.
    FOR EACH bIndex WHERE bIndex._File-Recid EQ RECID(bTable) NO-LOCK BY bIndex._Index-Name:
        PUT UNFORMATTED "  index=" bIndex._Index-Name
            " activeFlag=" bIndex._Active
            " unique=" bIndex._Unique
            " primary=" (RECID(bIndex) EQ bTable._Prime-Index)
            " word=" (bIndex._Wordidx EQ 1) SKIP.
        FOR EACH bComponent WHERE bComponent._Index-Recid EQ RECID(bIndex) NO-LOCK
            BY bComponent._Index-Seq:
            FIND bColumn WHERE RECID(bColumn) EQ bComponent._Field-Recid NO-LOCK.
            PUT UNFORMATTED "    " bComponent._Index-Seq " " bColumn._Field-Name
                " " (IF bComponent._Ascending THEN "ASC":u ELSE "DESC":u) SKIP.
        END.
    END.
END.

PUT UNFORMATTED "candidateTablesExcludingArtikel=" iCandidates SKIP.

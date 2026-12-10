PROCEDURE SavePilotPreview:
    DEFINE INPUT PARAMETER pcPath AS CHARACTER NO-UNDO.
    DEFINE VARIABLE hPicture AS COM-HANDLE NO-UNDO.
    DEFINE VARIABLE mOriginal AS MEMPTR NO-UNDO.
    DEFINE VARIABLE mCopy AS MEMPTR NO-UNDO.
    DEFINE VARIABLE iDeleted AS INTEGER NO-UNDO.
    DEFINE VARIABLE iWidth AS INTEGER NO-UNDO.
    DEFINE VARIABLE iHeight AS INTEGER NO-UNDO.
    DEFINE VARIABLE cMedia AS CHARACTER NO-UNDO.

    IF chOcxPrt:PageCount() NE 1 THEN
        RETURN ERROR "V12 preview must contain exactly one page.".
    ASSIGN chOcxPrt:PreviewPage = 1
           iWidth = INTEGER(chOcxPrt:PageWidth)
           iHeight = INTEGER(chOcxPrt:PageHeight)
           hPicture = chOcxPrt:Picture
           cMedia = pcPath + ".txt".
    IF NOT VALID-HANDLE(hPicture) THEN RETURN ERROR "VSPrinter returned no preview picture.".
    SET-POINTER-VALUE(mOriginal) = INT64(hPicture:Handle).
    RUN CopyEnhMetaFileA(INPUT mOriginal, INPUT pcPath, OUTPUT mCopy).
    RELEASE OBJECT hPicture.
    IF GET-POINTER-VALUE(mCopy) EQ 0 THEN RETURN ERROR "Could not save VSPrinter preview metafile.".
    RUN DeleteEnhMetaFile(INPUT mCopy, OUTPUT iDeleted).

    OUTPUT TO VALUE(cMedia).
    PUT UNFORMATTED iWidth SKIP iHeight SKIP.
    OUTPUT CLOSE.
    LOG-MANAGER:WRITE-MESSAGE("Saved VSPrinter preview, " + STRING(iWidth) + " x "
        + STRING(iHeight) + " twips; device=" + chOcxPrt:Device, "V12-PREVIEW").
END PROCEDURE.

PROCEDURE CopyEnhMetaFileA EXTERNAL "gdi32.dll":
    DEFINE INPUT PARAMETER phOriginal AS MEMPTR NO-UNDO.
    DEFINE INPUT PARAMETER pcPath AS CHARACTER NO-UNDO.
    DEFINE RETURN PARAMETER phCopy AS MEMPTR NO-UNDO.
END PROCEDURE.

PROCEDURE DeleteEnhMetaFile EXTERNAL "gdi32.dll":
    DEFINE INPUT PARAMETER phCopy AS MEMPTR NO-UNDO.
    DEFINE RETURN PARAMETER piDeleted AS LONG NO-UNDO.
END PROCEDURE.

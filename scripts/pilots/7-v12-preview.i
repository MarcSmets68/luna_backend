PROCEDURE ShowPilotPreview:
    DEFINE INPUT PARAMETER pcInfo AS CHARACTER NO-UNDO.
    DEFINE STREAM sPilotPreview.
    DEFINE VARIABLE iWidth AS INTEGER NO-UNDO.
    DEFINE VARIABLE iHeight AS INTEGER NO-UNDO.
    DEFINE VARIABLE iWindow AS INT64 NO-UNDO.

    IF NOT LOGICAL(chOcxPrt:Preview) OR chOcxPrt:PageCount() NE 1 THEN
        RETURN ERROR "V12 preview must contain exactly one page.".
    ASSIGN chOcxPrt:NavBar = 0
           chOcxPrt:ShowGuides = 0
           chOcxPrt:EmptyColor = 16711935
           chOcxPrt:ZoomMode = 0
           chOcxPrt:Zoom = 100
           iWidth = INTEGER(chOcxPrt:PageWidth)
           iHeight = INTEGER(chOcxPrt:PageHeight).

    DISABLE btPrint WITH FRAME {&FRAME-NAME}.
    FRAME {&FRAME-NAME}:VISIBLE = TRUE.
    RUN Proc_First.
    iWindow = INT64(chOcxPrt:hWnd).
    IF iWindow EQ ? OR iWindow EQ 0 THEN
        RETURN ERROR "VSPrinter supplied no preview window.".

    OUTPUT STREAM sPilotPreview TO VALUE(pcInfo).
    PUT STREAM sPilotPreview UNFORMATTED iWindow SKIP iWidth SKIP iHeight SKIP.
    OUTPUT STREAM sPilotPreview CLOSE.
    LOG-MANAGER:WRITE-MESSAGE("VSPrinter preview ready at 100%, " + STRING(iWidth) + " x "
        + STRING(iHeight) + " twips; device=" + chOcxPrt:Device, "V12-PREVIEW").

    PilotPreview:
    DO ON END-KEY UNDO PilotPreview, LEAVE PilotPreview:
        WAIT-FOR GO OF FRAME {&FRAME-NAME}.
    END.
END PROCEDURE.

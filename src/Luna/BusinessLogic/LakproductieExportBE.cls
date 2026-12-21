BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.LakproductieExportBE:

    METHOD PUBLIC VOID ExportCsv(OUTPUT pmCsv AS MEMPTR):
        DEFINE VARIABLE cFile AS CHARACTER NO-UNDO.

        cFile = SESSION:TEMP-DIRECTORY + "/lakproductie-" + GUID(GENERATE-UUID) + ".csv".
        RUN "Luna/BusinessLogic/WriteLakproductieCsv.p" (INPUT cFile).
        COPY-LOB FROM FILE cFile TO pmCsv.
        FINALLY:
            OS-DELETE VALUE(cFile).
        END FINALLY.
    END METHOD.

END CLASS.

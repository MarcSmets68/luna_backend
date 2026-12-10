BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.SessionTokenGenerator:

    METHOD PUBLIC STATIC CHARACTER GenerateToken():
        DEFINE VARIABLE rFirst  AS RAW NO-UNDO.
        DEFINE VARIABLE rSecond AS RAW NO-UNDO.
        DEFINE VARIABLE rThird  AS RAW NO-UNDO.

        ASSIGN
            rFirst  = GENERATE-PBE-SALT
            rSecond = GENERATE-PBE-SALT
            rThird  = GENERATE-PBE-SALT.

        RETURN LC(SUBSTRING(STRING(HEX-ENCODE(rFirst)) + STRING(HEX-ENCODE(rSecond)) +
                            STRING(HEX-ENCODE(rThird)), 1, 44)).
    END METHOD.

END CLASS.

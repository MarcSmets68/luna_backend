BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.GebruikerBE:

    DEFINE TEMP-TABLE ttGebruiker NO-UNDO SERIALIZE-NAME "items":u
        FIELD kode         AS CHARACTER SERIALIZE-NAME "kode":u
        FIELD naam         AS CHARACTER SERIALIZE-NAME "naam":u
        FIELD niveau       AS INTEGER   SERIALIZE-NAME "niveau":u
        FIELD swControle   AS LOGICAL   SERIALIZE-NAME "swControle":u
        FIELD swProductie  AS LOGICAL   SERIALIZE-NAME "swProductie":u
        FIELD swPlanning   AS LOGICAL   SERIALIZE-NAME "swPlanning":u
        FIELD passief      AS LOGICAL   SERIALIZE-NAME "passief":u.

    METHOD PUBLIC HANDLE GetGebruikers():

        EMPTY TEMP-TABLE ttGebruiker.

        FOR EACH gebruiker FIELDS(kode naam niveau swControle swProductie swPlanning passief)
            NO-LOCK BY gebruiker.kode:

            CREATE ttGebruiker.
            ASSIGN
                ttGebruiker.kode        = IF gebruiker.kode EQ ? THEN "":u ELSE gebruiker.kode
                ttGebruiker.naam        = IF gebruiker.naam EQ ? THEN "":u ELSE gebruiker.naam
                ttGebruiker.niveau      = IF gebruiker.niveau EQ ? THEN 0 ELSE gebruiker.niveau
                ttGebruiker.swControle  = gebruiker.swControle EQ TRUE
                ttGebruiker.swProductie = gebruiker.swProductie EQ TRUE
                ttGebruiker.swPlanning  = gebruiker.swPlanning EQ TRUE
                ttGebruiker.passief     = gebruiker.passief EQ TRUE
                .
        END.

        RETURN TEMP-TABLE ttGebruiker:HANDLE.

    END METHOD.

END CLASS.

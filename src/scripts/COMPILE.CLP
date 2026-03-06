             PGM        PARM(&SRCLIB &TGTLIB)

/*=====================================================================*/
/* Program: COMPILE.CLP                                                */
/* Description: Compile all RPG/LE programs and service programs       */
/*              for PFCOSUPLD application                              */
/* Created: 2026-03-06                                                 */
/*                                                                     */
/* Parameters:                                                         */
/*   &SRCLIB - Source library containing RPGLE source members          */
/*   &TGTLIB - Target library for compiled objects                     */
/*                                                                     */
/* Usage:                                                              */
/*   CALL COMPILE PARM(QRPGLESRC MYLIB)                               */
/*=====================================================================*/

             DCL        VAR(&SRCLIB) TYPE(*CHAR) LEN(10)
             DCL        VAR(&TGTLIB) TYPE(*CHAR) LEN(10)
             DCL        VAR(&MSGID) TYPE(*CHAR) LEN(7)
             DCL        VAR(&MSGDTA) TYPE(*CHAR) LEN(512)

             SNDPGMMSG  MSG('Starting compilation process...') +
                          TOPGMQ(*EXT) MSGTYPE(*STATUS)

/*---------------------------------------------------------------------*/
/* Step 1: Create Physical File from DDS                              */
/*---------------------------------------------------------------------*/
             SNDPGMMSG  MSG('Step 1: Creating physical file CUSTMAST') +
                          TOPGMQ(*EXT) MSGTYPE(*STATUS)

             MONMSG     MSGID(CPF0000) EXEC(GOTO CMDLBL(STEP2))

             CRTPF      FILE(&TGTLIB/CUSTMAST) +
                          SRCFILE(&SRCLIB/QDDSSRC) +
                          SRCMBR(CUSTMAST) +
                          OPTION(*EVENTF) +
                          GENLVL(10) +
                          TEXT('Customer Master File')

             MONMSG     MSGID(CPF7302) /* File already exists */

/*---------------------------------------------------------------------*/
/* Step 2: Compile Service Program - LOGSVC (Logging Service)         */
/*---------------------------------------------------------------------*/
 STEP2:      SNDPGMMSG  MSG('Step 2: Compiling LOGSVC service +
                          program') TOPGMQ(*EXT) MSGTYPE(*STATUS)

             CRTRPGMOD  MODULE(&TGTLIB/LOGSVC) +
                          SRCFILE(&SRCLIB/QRPGLESRC) +
                          SRCMBR(LOGSVC) +
                          DBGVIEW(*LIST) +
                          OPTION(*EVENTF) +
                          TEXT('Logging Service Module')

             MONMSG     MSGID(CPF0000) EXEC(GOTO CMDLBL(ERROR))

             CRTSRVPGM  SRVPGM(&TGTLIB/LOGSVC) +
                          MODULE(&TGTLIB/LOGSVC) +
                          EXPORT(*ALL) +
                          ACTGRP(*CALLER) +
                          TEXT('Logging Service Program')

             MONMSG     MSGID(CPF0000) EXEC(GOTO CMDLBL(ERROR))

/*---------------------------------------------------------------------*/
/* Step 3: Compile Service Program - CFGMGR (Configuration Manager)   */
/*---------------------------------------------------------------------*/
             SNDPGMMSG  MSG('Step 3: Compiling CFGMGR service +
                          program') TOPGMQ(*EXT) MSGTYPE(*STATUS)

             CRTRPGMOD  MODULE(&TGTLIB/CFGMGR) +
                          SRCFILE(&SRCLIB/QRPGLESRC) +
                          SRCMBR(CFGMGR) +
                          DBGVIEW(*LIST) +
                          OPTION(*EVENTF) +
                          TEXT('Configuration Manager Module')

             MONMSG     MSGID(CPF0000) EXEC(GOTO CMDLBL(ERROR))

             CRTSRVPGM  SRVPGM(&TGTLIB/CFGMGR) +
                          MODULE(&TGTLIB/CFGMGR) +
                          EXPORT(*ALL) +
                          ACTGRP(*CALLER) +
                          TEXT('Configuration Manager Service Program')

             MONMSG     MSGID(CPF0000) EXEC(GOTO CMDLBL(ERROR))

/*---------------------------------------------------------------------*/
/* Step 4: Compile Service Program - ERRHDLR (Error Handler)          */
/*---------------------------------------------------------------------*/
             SNDPGMMSG  MSG('Step 4: Compiling ERRHDLR service +
                          program') TOPGMQ(*EXT) MSGTYPE(*STATUS)

             CRTRPGMOD  MODULE(&TGTLIB/ERRHDLR) +
                          SRCFILE(&SRCLIB/QRPGLESRC) +
                          SRCMBR(ERRHDLR) +
                          DBGVIEW(*LIST) +
                          OPTION(*EVENTF) +
                          TEXT('Error Handler Module')

             MONMSG     MSGID(CPF0000) EXEC(GOTO CMDLBL(ERROR))

             CRTSRVPGM  SRVPGM(&TGTLIB/ERRHDLR) +
                          MODULE(&TGTLIB/ERRHDLR) +
                          BNDSRVPGM(&TGTLIB/LOGSVC) +
                          EXPORT(*ALL) +
                          ACTGRP(*CALLER) +
                          TEXT('Error Handler Service Program')

             MONMSG     MSGID(CPF0000) EXEC(GOTO CMDLBL(ERROR))

/*---------------------------------------------------------------------*/
/* Step 5: Compile Service Program - PFTOTEXT (PF to Text Converter)  */
/*---------------------------------------------------------------------*/
             SNDPGMMSG  MSG('Step 5: Compiling PFTOTEXT service +
                          program') TOPGMQ(*EXT) MSGTYPE(*STATUS)

             CRTRPGMOD  MODULE(&TGTLIB/PFTOTEXT) +
                          SRCFILE(&SRCLIB/QRPGLESRC) +
                          SRCMBR(PFTOTEXT) +
                          DBGVIEW(*LIST) +
                          OPTION(*EVENTF) +
                          TEXT('PF to Text Converter Module')

             MONMSG     MSGID(CPF0000) EXEC(GOTO CMDLBL(ERROR))

             CRTSRVPGM  SRVPGM(&TGTLIB/PFTOTEXT) +
                          MODULE(&TGTLIB/PFTOTEXT) +
                          BNDSRVPGM(&TGTLIB/LOGSVC &TGTLIB/ERRHDLR) +
                          EXPORT(*ALL) +
                          ACTGRP(*CALLER) +
                          TEXT('PF to Text Converter Service Program')

             MONMSG     MSGID(CPF0000) EXEC(GOTO CMDLBL(ERROR))

/*---------------------------------------------------------------------*/
/* Step 6: Compile Service Program - QDLSUPLD (QDLS Upload)           */
/*---------------------------------------------------------------------*/
             SNDPGMMSG  MSG('Step 6: Compiling QDLSUPLD service +
                          program') TOPGMQ(*EXT) MSGTYPE(*STATUS)

             CRTRPGMOD  MODULE(&TGTLIB/QDLSUPLD) +
                          SRCFILE(&SRCLIB/QRPGLESRC) +
                          SRCMBR(QDLSUPLD) +
                          DBGVIEW(*LIST) +
                          OPTION(*EVENTF) +
                          TEXT('QDLS Upload Module')

             MONMSG     MSGID(CPF0000) EXEC(GOTO CMDLBL(ERROR))

             CRTSRVPGM  SRVPGM(&TGTLIB/QDLSUPLD) +
                          MODULE(&TGTLIB/QDLSUPLD) +
                          BNDSRVPGM(&TGTLIB/LOGSVC &TGTLIB/ERRHDLR) +
                          EXPORT(*ALL) +
                          ACTGRP(*CALLER) +
                          TEXT('QDLS Upload Service Program')

             MONMSG     MSGID(CPF0000) EXEC(GOTO CMDLBL(ERROR))

/*---------------------------------------------------------------------*/
/* Step 7: Compile Service Program - COSUPLD (COS Upload)             */
/*---------------------------------------------------------------------*/
             SNDPGMMSG  MSG('Step 7: Compiling COSUPLD service +
                          program') TOPGMQ(*EXT) MSGTYPE(*STATUS)

             CRTRPGMOD  MODULE(&TGTLIB/COSUPLD) +
                          SRCFILE(&SRCLIB/QRPGLESRC) +
                          SRCMBR(COSUPLD) +
                          DBGVIEW(*LIST) +
                          OPTION(*EVENTF) +
                          TEXT('COS Upload Module')

             MONMSG     MSGID(CPF0000) EXEC(GOTO CMDLBL(ERROR))

             /* Note: Add HTTPAPI service program binding when available */
             CRTSRVPGM  SRVPGM(&TGTLIB/COSUPLD) +
                          MODULE(&TGTLIB/COSUPLD) +
                          BNDSRVPGM(&TGTLIB/LOGSVC &TGTLIB/ERRHDLR) +
                          EXPORT(*ALL) +
                          ACTGRP(*CALLER) +
                          TEXT('COS Upload Service Program')

             MONMSG     MSGID(CPF0000) EXEC(GOTO CMDLBL(ERROR))

/*---------------------------------------------------------------------*/
/* Step 8: Compile Main Program - PFCOSUPLD                            */
/*---------------------------------------------------------------------*/
             SNDPGMMSG  MSG('Step 8: Compiling PFCOSUPLD main +
                          program') TOPGMQ(*EXT) MSGTYPE(*STATUS)

             CRTBNDRPG  PGM(&TGTLIB/PFCOSUPLD) +
                          SRCFILE(&SRCLIB/QRPGLESRC) +
                          SRCMBR(PFCOSUPLD) +
                          DFTACTGRP(*NO) +
                          ACTGRP(*NEW) +
                          DBGVIEW(*LIST) +
                          OPTION(*EVENTF) +
                          BNDDIR(*NONE) +
                          TEXT('PF to COS Upload Main Program')

             /* Alternative: Create module and program separately */
             /* CRTRPGMOD  MODULE(&TGTLIB/PFCOSUPLD) ... */
             /* CRTPGM     PGM(&TGTLIB/PFCOSUPLD) ... */

             MONMSG     MSGID(CPF0000) EXEC(GOTO CMDLBL(ERROR))

/*---------------------------------------------------------------------*/
/* Success - All compilations completed                                */
/*---------------------------------------------------------------------*/
             SNDPGMMSG  MSG('Compilation completed successfully!') +
                          TOPGMQ(*EXT) MSGTYPE(*COMP)

             SNDPGMMSG  MSG('All objects created in library ' *CAT +
                          &TGTLIB) TOPGMQ(*EXT) MSGTYPE(*COMP)

             GOTO       CMDLBL(ENDPGM)

/*---------------------------------------------------------------------*/
/* Error Handler                                                       */
/*---------------------------------------------------------------------*/
 ERROR:      RCVMSG     MSGTYPE(*EXCP) MSGDTA(&MSGDTA) MSGID(&MSGID)

             SNDPGMMSG  MSG('Compilation failed: ' *CAT &MSGID *CAT +
                          ' - ' *CAT &MSGDTA) TOPGMQ(*EXT) +
                          MSGTYPE(*ESCAPE)

/*---------------------------------------------------------------------*/
/* End Program                                                         */
/*---------------------------------------------------------------------*/
 ENDPGM:     ENDPGM
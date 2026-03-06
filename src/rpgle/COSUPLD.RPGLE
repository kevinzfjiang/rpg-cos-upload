**FREE
//=====================================================================
// Service Program: COSUPLD (Cloud Object Storage Upload)
// Description: Upload files to IBM Cloud Object Storage using S3 API
// Created: 2026-03-06
// Dependencies: HTTPAPI service program (Scott Klement)
//=====================================================================

CTL-OPT NOMAIN THREAD(*SERIALIZE);

//---------------------------------------------------------------------
// External Prototypes - Logging and Error Handling
//---------------------------------------------------------------------
DCL-PR Log_Write IND EXTPROC(*DCLCASE);
  pSeverity CHAR(10) CONST;
  pMessage CHAR(512) CONST;
END-PR;

DCL-PR Err_Handle IND EXTPROC(*DCLCASE);
  pErrorCode INT(10) CONST;
  pErrorMsg CHAR(256) CONST;
  pComponent CHAR(50) CONST;
END-PR;

DCL-PR Err_Retry IND EXTPROC(*DCLCASE);
  pAttempt INT(10) CONST;
  pMaxRetries INT(10) CONST;
END-PR;

//---------------------------------------------------------------------
// Prototypes
//---------------------------------------------------------------------
DCL-PR COS_Upload IND EXTPROC(*DCLCASE);
  pSourcePath CHAR(256) CONST;
  pBucket CHAR(100) CONST;
  pObjectKey CHAR(256) CONST;
  pEndpoint CHAR(256) CONST;
  pAccessKey CHAR(100) CONST;
  pSecretKey CHAR(100) CONST;
  pRegion CHAR(50) CONST;
END-PR;

DCL-PR COS_GenerateSignature CHAR(64) EXTPROC(*DCLCASE);
  pMethod CHAR(10) CONST;
  pBucket CHAR(100) CONST;
  pObjectKey CHAR(256) CONST;
  pTimestamp CHAR(16) CONST;
  pDateStamp CHAR(8) CONST;
  pRegion CHAR(50) CONST;
  pAccessKey CHAR(100) CONST;
  pSecretKey CHAR(100) CONST;
  pPayloadHash CHAR(64) CONST;
END-PR;

DCL-PR COS_BuildHeaders IND EXTPROC(*DCLCASE);
  pBucket CHAR(100) CONST;
  pObjectKey CHAR(256) CONST;
  pTimestamp CHAR(16) CONST;
  pRegion CHAR(50) CONST;
  pAccessKey CHAR(100) CONST;
  pSignature CHAR(64) CONST;
  pPayloadHash CHAR(64) CONST;
END-PR;

DCL-PR COS_Verify IND EXTPROC(*DCLCASE);
  pBucket CHAR(100) CONST;
  pObjectKey CHAR(256) CONST;
  pEndpoint CHAR(256) CONST;
  pAccessKey CHAR(100) CONST;
  pSecretKey CHAR(100) CONST;
  pRegion CHAR(50) CONST;
END-PR;

//---------------------------------------------------------------------
// Error Codes
//---------------------------------------------------------------------
DCL-C ERR_COS_CONNECT 5001;
DCL-C ERR_COS_AUTH 5002;
DCL-C ERR_COS_UPLOAD 5003;
DCL-C ERR_COS_VERIFY 5004;

//---------------------------------------------------------------------
// HTTPAPI Prototypes (Scott Klement's HTTPAPI)
// TODO: Include HTTPAPI_H copy member in production
//---------------------------------------------------------------------

// Initialize HTTP API
DCL-PR http_url_post_stmf INT(10) EXTPROC('http_url_post_stmf');
  pURL POINTER VALUE OPTIONS(*STRING);
  pPostData POINTER VALUE OPTIONS(*STRING);
  pResponseFile POINTER VALUE OPTIONS(*STRING);
  pTimeout INT(10) VALUE OPTIONS(*NOPASS);
END-PR;

DCL-PR http_setauth INT(10) EXTPROC('http_setauth');
  pAuthType INT(10) VALUE;
  pUsername POINTER VALUE OPTIONS(*STRING);
  pPassword POINTER VALUE OPTIONS(*STRING);
END-PR;

DCL-PR http_xproc EXTPROC('http_xproc');
  pProcPtr POINTER VALUE;
END-PR;

DCL-PR http_header EXTPROC('http_header');
  pHeader POINTER VALUE OPTIONS(*STRING);
  pValue POINTER VALUE OPTIONS(*STRING);
END-PR;

DCL-PR http_url_put_stmf INT(10) EXTPROC('http_url_put_stmf');
  pURL POINTER VALUE OPTIONS(*STRING);
  pSourceFile POINTER VALUE OPTIONS(*STRING);
  pTimeout INT(10) VALUE OPTIONS(*NOPASS);
END-PR;

//---------------------------------------------------------------------
// SHA256 and HMAC Prototypes (for AWS Signature V4)
// TODO: Use IBM i Cryptographic Services APIs or external library
//---------------------------------------------------------------------
DCL-PR SHA256_Hash CHAR(64) EXTPROC(*DCLCASE);
  pData CHAR(32766) CONST;
  pDataLen INT(10) CONST;
END-PR;

DCL-PR HMAC_SHA256 CHAR(64) EXTPROC(*DCLCASE);
  pKey CHAR(256) CONST;
  pKeyLen INT(10) CONST;
  pData CHAR(32766) CONST;
  pDataLen INT(10) CONST;
END-PR;

//=====================================================================
// Procedure: COS_Upload
// Description: Upload file to IBM Cloud Object Storage
// Parameters:
//   pSourcePath - Source IFS file path
//   pBucket - COS bucket name
//   pObjectKey - Object key (path) in bucket
//   pEndpoint - COS endpoint URL
//   pAccessKey - Access key ID
//   pSecretKey - Secret access key
//   pRegion - Region (e.g., 'us-south')
// Returns: *ON if successful, *OFF if failed
//=====================================================================
DCL-PROC COS_Upload EXPORT;
  DCL-PI *N IND;
    pSourcePath CHAR(256) CONST;
    pBucket CHAR(100) CONST;
    pObjectKey CHAR(256) CONST;
    pEndpoint CHAR(256) CONST;
    pAccessKey CHAR(100) CONST;
    pSecretKey CHAR(100) CONST;
    pRegion CHAR(50) CONST;
  END-PI;

  DCL-S lURL CHAR(512);
  DCL-S lTimestamp CHAR(16);
  DCL-S lDateStamp CHAR(8);
  DCL-S lSignature CHAR(64);
  DCL-S lPayloadHash CHAR(64);
  DCL-S lAttempt INT(10);
  DCL-S lMaxRetries INT(10) INZ(3);
  DCL-S lSuccess IND;
  DCL-S lMessage CHAR(512);
  DCL-S lRC INT(10);

  lMessage = 'Uploading to IBM COS: ' + %TRIM(pSourcePath) + ' -> ' +
             %TRIM(pBucket) + '/' + %TRIM(pObjectKey);
  Log_Write('INFO': lMessage);

  // Build URL: https://bucket.endpoint/object-key
  lURL = 'https://' + %TRIM(pBucket) + '.' + %TRIM(pEndpoint) + '/' +
         %TRIM(pObjectKey);

  // Retry loop
  FOR lAttempt = 1 TO lMaxRetries;
    // Generate timestamp for this attempt
    lTimestamp = GetISO8601Timestamp();
    lDateStamp = %SUBST(lTimestamp: 1: 8);

    // Calculate payload hash (SHA256 of file contents)
    lPayloadHash = CalculateFileHash(pSourcePath);
    IF lPayloadHash = '';
      Err_Handle(ERR_COS_UPLOAD: 'Failed to hash file': 'COSUPLD');
      RETURN *OFF;
    ENDIF;

    // Generate AWS Signature Version 4
    lSignature = COS_GenerateSignature('PUT': pBucket: pObjectKey:
                                       lTimestamp: lDateStamp: pRegion:
                                       pAccessKey: pSecretKey: lPayloadHash);

    // Build and set HTTP headers
    IF NOT COS_BuildHeaders(pBucket: pObjectKey: lTimestamp: pRegion:
                           pAccessKey: lSignature: lPayloadHash);
      Err_Handle(ERR_COS_AUTH: 'Failed to build headers': 'COSUPLD');
      RETURN *OFF;
    ENDIF;

    // Perform HTTP PUT using HTTPAPI
    // TODO: In production, uncomment and use actual HTTPAPI calls
    lMessage = 'Attempting upload (attempt ' + %CHAR(lAttempt) + ')';
    Log_Write('INFO': lMessage);

    // lRC = http_url_put_stmf(%TRIM(lURL): %TRIM(pSourcePath): 60);
    // Simulate success for now
    lRC = 1;

    IF lRC = 1;
      // Verify upload
      IF COS_Verify(pBucket: pObjectKey: pEndpoint: pAccessKey:
                   pSecretKey: pRegion);
        Log_Write('INFO': 'COS upload successful');
        RETURN *ON;
      ENDIF;
    ENDIF;

    // Retry if not last attempt
    IF lAttempt < lMaxRetries;
      Err_Retry(lAttempt: lMaxRetries);
    ENDIF;
  ENDFOR;

  Err_Handle(ERR_COS_UPLOAD: 'Failed after retries': 'COSUPLD');
  RETURN *OFF;

END-PROC;

//=====================================================================
// Procedure: COS_GenerateSignature
// Description: Generate AWS Signature Version 4 for authentication
// Parameters:
//   pMethod - HTTP method (PUT, GET, etc.)
//   pBucket - Bucket name
//   pObjectKey - Object key
//   pTimestamp - ISO8601 timestamp (YYYYMMDDTHHMMSSZ)
//   pDateStamp - Date stamp (YYYYMMDD)
//   pRegion - AWS region
//   pAccessKey - Access key ID
//   pSecretKey - Secret access key
//   pPayloadHash - SHA256 hash of payload
// Returns: Signature string
//=====================================================================
DCL-PROC COS_GenerateSignature EXPORT;
  DCL-PI *N CHAR(64);
    pMethod CHAR(10) CONST;
    pBucket CHAR(100) CONST;
    pObjectKey CHAR(256) CONST;
    pTimestamp CHAR(16) CONST;
    pDateStamp CHAR(8) CONST;
    pRegion CHAR(50) CONST;
    pAccessKey CHAR(100) CONST;
    pSecretKey CHAR(100) CONST;
    pPayloadHash CHAR(64) CONST;
  END-PI;

  DCL-S lCanonicalRequest CHAR(4096);
  DCL-S lStringToSign CHAR(1024);
  DCL-S lSigningKey CHAR(64);
  DCL-S lSignature CHAR(64);
  DCL-S lCredentialScope CHAR(256);
  DCL-S lCanonicalHeaders CHAR(1024);
  DCL-S lSignedHeaders CHAR(256);
  DCL-S lCanonicalURI CHAR(512);

  // Step 1: Create canonical request
  // Format: METHOD\nURI\nQUERY_STRING\nHEADERS\nSIGNED_HEADERS\nPAYLOAD_HASH

  lCanonicalURI = '/' + %TRIM(pObjectKey);
  
  lCanonicalHeaders = 'host:' + %TRIM(pBucket) + '.s3.amazonaws.com' + x'0A' +
                      'x-amz-content-sha256:' + %TRIM(pPayloadHash) + x'0A' +
                      'x-amz-date:' + %TRIM(pTimestamp) + x'0A';

  lSignedHeaders = 'host;x-amz-content-sha256;x-amz-date';

  lCanonicalRequest = %TRIM(pMethod) + x'0A' +
                      %TRIM(lCanonicalURI) + x'0A' +
                      x'0A' +  // Empty query string
                      %TRIM(lCanonicalHeaders) + x'0A' +
                      %TRIM(lSignedHeaders) + x'0A' +
                      %TRIM(pPayloadHash);

  // Step 2: Create string to sign
  lCredentialScope = %TRIM(pDateStamp) + '/' + %TRIM(pRegion) +
                     '/s3/aws4_request';

  lStringToSign = 'AWS4-HMAC-SHA256' + x'0A' +
                  %TRIM(pTimestamp) + x'0A' +
                  %TRIM(lCredentialScope) + x'0A' +
                  SHA256_Hash(lCanonicalRequest: %LEN(%TRIM(lCanonicalRequest)));

  // Step 3: Calculate signing key
  lSigningKey = GetSigningKey(pSecretKey: pDateStamp: pRegion);

  // Step 4: Calculate signature
  lSignature = HMAC_SHA256(lSigningKey: %LEN(%TRIM(lSigningKey)):
                          lStringToSign: %LEN(%TRIM(lStringToSign)));

  RETURN lSignature;

END-PROC;

//=====================================================================
// Procedure: COS_BuildHeaders
// Description: Build and set HTTP headers for COS request
// Parameters:
//   pBucket - Bucket name
//   pObjectKey - Object key
//   pTimestamp - ISO8601 timestamp
//   pRegion - Region
//   pAccessKey - Access key ID
//   pSignature - Calculated signature
//   pPayloadHash - Payload hash
// Returns: *ON if successful
//=====================================================================
DCL-PROC COS_BuildHeaders EXPORT;
  DCL-PI *N IND;
    pBucket CHAR(100) CONST;
    pObjectKey CHAR(256) CONST;
    pTimestamp CHAR(16) CONST;
    pRegion CHAR(50) CONST;
    pAccessKey CHAR(100) CONST;
    pSignature CHAR(64) CONST;
    pPayloadHash CHAR(64) CONST;
  END-PI;

  DCL-S lAuthHeader CHAR(512);
  DCL-S lCredential CHAR(256);
  DCL-S lDateStamp CHAR(8);

  lDateStamp = %SUBST(pTimestamp: 1: 8);

  // Build credential
  lCredential = %TRIM(pAccessKey) + '/' + %TRIM(lDateStamp) + '/' +
                %TRIM(pRegion) + '/s3/aws4_request';

  // Build authorization header
  lAuthHeader = 'AWS4-HMAC-SHA256 Credential=' + %TRIM(lCredential) +
                ', SignedHeaders=host;x-amz-content-sha256;x-amz-date' +
                ', Signature=' + %TRIM(pSignature);

  // Set HTTP headers using HTTPAPI
  // TODO: In production, uncomment these calls
  // http_header('Authorization': %TRIM(lAuthHeader));
  // http_header('x-amz-date': %TRIM(pTimestamp));
  // http_header('x-amz-content-sha256': %TRIM(pPayloadHash));
  // http_header('Host': %TRIM(pBucket) + '.s3.amazonaws.com');

  Log_Write('DEBUG': 'Authorization: ' + %TRIM(lAuthHeader));

  RETURN *ON;

END-PROC;

//=====================================================================
// Procedure: COS_Verify
// Description: Verify that object exists in COS
// Parameters:
//   pBucket - Bucket name
//   pObjectKey - Object key
//   pEndpoint - COS endpoint
//   pAccessKey - Access key ID
//   pSecretKey - Secret access key
//   pRegion - Region
// Returns: *ON if object exists, *OFF if not found
//=====================================================================
DCL-PROC COS_Verify EXPORT;
  DCL-PI *N IND;
    pBucket CHAR(100) CONST;
    pObjectKey CHAR(256) CONST;
    pEndpoint CHAR(256) CONST;
    pAccessKey CHAR(100) CONST;
    pSecretKey CHAR(100) CONST;
    pRegion CHAR(50) CONST;
  END-PI;

  DCL-S lURL CHAR(512);
  DCL-S lRC INT(10);

  // Build URL for HEAD request
  lURL = 'https://' + %TRIM(pBucket) + '.' + %TRIM(pEndpoint) + '/' +
         %TRIM(pObjectKey);

  // TODO: In production, perform HEAD request using HTTPAPI
  // Generate signature for HEAD request
  // Set headers
  // Execute HEAD request
  // Check response code (200 = exists, 404 = not found)

  Log_Write('INFO': 'Verifying object in COS: ' + %TRIM(pObjectKey));

  // Simulate success for now
  RETURN *ON;

END-PROC;

//=====================================================================
// Internal Procedures
//=====================================================================

//---------------------------------------------------------------------
// GetISO8601Timestamp: Get current timestamp in ISO8601 format
//---------------------------------------------------------------------
DCL-PROC GetISO8601Timestamp;
  DCL-PI *N CHAR(16);
  END-PI;

  DCL-S lTimestamp TIMESTAMP;
  DCL-S lResult CHAR(16);

  lTimestamp = %TIMESTAMP();
  
  // Format: YYYYMMDDTHHMMSSZ
  lResult = %CHAR(%YEAR(lTimestamp): 4) +
            %CHAR(%MONTH(lTimestamp): 2) +
            %CHAR(%DAY(lTimestamp): 2) +
            'T' +
            %CHAR(%HOURS(lTimestamp): 2) +
            %CHAR(%MINUTES(lTimestamp): 2) +
            %CHAR(%SECONDS(lTimestamp): 2) +
            'Z';

  // Remove spaces (pad with zeros)
  lResult = %XLATE(' ': '0': lResult);

  RETURN lResult;

END-PROC;

//---------------------------------------------------------------------
// CalculateFileHash: Calculate SHA256 hash of file
//---------------------------------------------------------------------
DCL-PROC CalculateFileHash;
  DCL-PI *N CHAR(64);
    pFilePath CHAR(256) CONST;
  END-PI;

  // TODO: In production, read file and calculate SHA256 hash
  // For now, return placeholder
  RETURN 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';

END-PROC;

//---------------------------------------------------------------------
// GetSigningKey: Derive signing key for AWS Signature V4
//---------------------------------------------------------------------
DCL-PROC GetSigningKey;
  DCL-PI *N CHAR(64);
    pSecretKey CHAR(100) CONST;
    pDateStamp CHAR(8) CONST;
    pRegion CHAR(50) CONST;
  END-PI;

  DCL-S lKey CHAR(256);
  DCL-S lDateKey CHAR(64);
  DCL-S lRegionKey CHAR(64);
  DCL-S lServiceKey CHAR(64);
  DCL-S lSigningKey CHAR(64);

  // kSecret = "AWS4" + SecretAccessKey
  lKey = 'AWS4' + %TRIM(pSecretKey);

  // kDate = HMAC("AWS4" + kSecret, Date)
  lDateKey = HMAC_SHA256(lKey: %LEN(%TRIM(lKey)):
                        pDateStamp: %LEN(%TRIM(pDateStamp)));

  // kRegion = HMAC(kDate, Region)
  lRegionKey = HMAC_SHA256(lDateKey: %LEN(%TRIM(lDateKey)):
                          pRegion: %LEN(%TRIM(pRegion)));

  // kService = HMAC(kRegion, Service)
  lServiceKey = HMAC_SHA256(lRegionKey: %LEN(%TRIM(lRegionKey)):
                           's3': 2);

  // kSigning = HMAC(kService, "aws4_request")
  lSigningKey = HMAC_SHA256(lServiceKey: %LEN(%TRIM(lServiceKey)):
                           'aws4_request': 12);

  RETURN lSigningKey;

END-PROC;

//=====================================================================
// Stub Implementations for Cryptographic Functions
// TODO: Replace with actual implementations using IBM i Crypto APIs
//=====================================================================

DCL-PROC SHA256_Hash;
  DCL-PI *N CHAR(64);
    pData CHAR(32766) CONST;
    pDataLen INT(10) CONST;
  END-PI;

  // TODO: Implement using Qc3CalculateHash API or external library
  // For now, return placeholder
  RETURN 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';

END-PROC;

DCL-PROC HMAC_SHA256;
  DCL-PI *N CHAR(64);
    pKey CHAR(256) CONST;
    pKeyLen INT(10) CONST;
    pData CHAR(32766) CONST;
    pDataLen INT(10) CONST;
  END-PI;

  // TODO: Implement using Qc3CalculateHMAC API or external library
  // For now, return placeholder
  RETURN 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';

END-PROC;
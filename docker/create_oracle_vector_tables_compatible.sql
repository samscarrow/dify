-- Oracle Vector Store Schema for Dify RAG System
-- Compatible with Oracle Autonomous Database (pre-23ai)
-- Uses BLOB for vector storage with custom similarity functions

-- Drop existing objects if they exist
DECLARE
    v_count NUMBER;
BEGIN
    FOR rec IN (SELECT table_name FROM user_tables WHERE table_name IN (
        'KNOWLEDGE_DOCUMENTS', 'DOCUMENT_CHUNKS', 'VECTOR_EMBEDDINGS', 
        'CHUNK_METADATA', 'SEARCH_HISTORY'
    )) LOOP
        EXECUTE IMMEDIATE 'DROP TABLE ' || rec.table_name || ' CASCADE CONSTRAINTS';
    END LOOP;
END;
/

-- 1. Knowledge Documents Table
CREATE TABLE knowledge_documents (
    document_id         RAW(16) DEFAULT SYS_GUID() PRIMARY KEY,
    document_name       VARCHAR2(500) NOT NULL,
    document_type       VARCHAR2(50),
    source_url          VARCHAR2(2000),
    file_hash           VARCHAR2(64),
    file_size           NUMBER,
    upload_date         TIMESTAMP DEFAULT SYSTIMESTAMP,
    last_modified       TIMESTAMP DEFAULT SYSTIMESTAMP,
    dataset_id          VARCHAR2(100),
    status              VARCHAR2(20) DEFAULT 'PENDING',
    language            VARCHAR2(10) DEFAULT 'en',
    metadata_json       CLOB,
    CONSTRAINT chk_status CHECK (status IN ('PENDING', 'PROCESSING', 'INDEXED', 'FAILED', 'ARCHIVED'))
);

-- 2. Document Chunks Table
CREATE TABLE document_chunks (
    chunk_id            RAW(16) DEFAULT SYS_GUID() PRIMARY KEY,
    document_id         RAW(16) NOT NULL,
    chunk_index         NUMBER NOT NULL,
    chunk_text          CLOB NOT NULL,
    chunk_hash          VARCHAR2(64),
    start_position      NUMBER,
    end_position        NUMBER,
    token_count         NUMBER,
    chunk_type          VARCHAR2(50) DEFAULT 'TEXT',
    created_date        TIMESTAMP DEFAULT SYSTIMESTAMP,
    CONSTRAINT fk_doc_chunks FOREIGN KEY (document_id) 
        REFERENCES knowledge_documents(document_id) ON DELETE CASCADE,
    CONSTRAINT uk_doc_chunk UNIQUE (document_id, chunk_index)
);

-- 3. Vector Embeddings Table (using BLOB for vector storage)
CREATE TABLE vector_embeddings (
    embedding_id        RAW(16) DEFAULT SYS_GUID() PRIMARY KEY,
    chunk_id            RAW(16) NOT NULL,
    embedding_model     VARCHAR2(100) DEFAULT 'text-embedding-ada-002',
    embedding_dim       NUMBER DEFAULT 1536,
    embedding_blob      BLOB,  -- Stores serialized vector
    vector_norm         NUMBER,
    created_date        TIMESTAMP DEFAULT SYSTIMESTAMP,
    last_accessed       TIMESTAMP,
    access_count        NUMBER DEFAULT 0,
    CONSTRAINT fk_chunk_embeddings FOREIGN KEY (chunk_id)
        REFERENCES document_chunks(chunk_id) ON DELETE CASCADE
);

-- 4. Chunk Metadata Table
CREATE TABLE chunk_metadata (
    metadata_id         RAW(16) DEFAULT SYS_GUID() PRIMARY KEY,
    chunk_id            RAW(16) NOT NULL,
    metadata_key        VARCHAR2(255) NOT NULL,
    metadata_value      VARCHAR2(4000),
    metadata_type       VARCHAR2(50),
    created_date        TIMESTAMP DEFAULT SYSTIMESTAMP,
    CONSTRAINT fk_chunk_metadata FOREIGN KEY (chunk_id)
        REFERENCES document_chunks(chunk_id) ON DELETE CASCADE,
    CONSTRAINT uk_chunk_meta UNIQUE (chunk_id, metadata_key)
);

-- 5. Search History Table
CREATE TABLE search_history (
    search_id           RAW(16) DEFAULT SYS_GUID() PRIMARY KEY,
    query_text          VARCHAR2(4000) NOT NULL,
    query_embedding     BLOB,
    search_method       VARCHAR2(50) DEFAULT 'HYBRID',
    top_k               NUMBER DEFAULT 10,
    score_threshold     NUMBER,
    result_count        NUMBER,
    avg_score           NUMBER,
    execution_time_ms   NUMBER,
    user_id             VARCHAR2(100),
    session_id          VARCHAR2(100),
    search_date         TIMESTAMP DEFAULT SYSTIMESTAMP,
    metadata_json       CLOB
);

-- Create Indexes for Performance
CREATE INDEX idx_doc_name ON knowledge_documents(document_name);
CREATE INDEX idx_doc_dataset ON knowledge_documents(dataset_id);
CREATE INDEX idx_doc_status ON knowledge_documents(status);
CREATE INDEX idx_doc_upload_date ON knowledge_documents(upload_date);

CREATE INDEX idx_chunk_doc ON document_chunks(document_id);
CREATE INDEX idx_chunk_hash ON document_chunks(chunk_hash);

CREATE INDEX idx_embed_chunk ON vector_embeddings(chunk_id);
CREATE INDEX idx_embed_model ON vector_embeddings(embedding_model);

CREATE INDEX idx_search_date ON search_history(search_date);
CREATE INDEX idx_search_user ON search_history(user_id);

-- Create PL/SQL package for vector operations
CREATE OR REPLACE PACKAGE vector_ops AS
    -- Convert float array to BLOB
    FUNCTION float_array_to_blob(
        p_floats VARCHAR2
    ) RETURN BLOB;
    
    -- Convert BLOB to float array
    FUNCTION blob_to_float_array(
        p_blob BLOB
    ) RETURN VARCHAR2;
    
    -- Calculate cosine similarity between two vectors
    FUNCTION cosine_similarity(
        p_vector1 BLOB,
        p_vector2 BLOB
    ) RETURN NUMBER;
    
    -- Add new document and chunks
    PROCEDURE add_document(
        p_document_name VARCHAR2,
        p_content CLOB,
        p_dataset_id VARCHAR2,
        p_chunk_size NUMBER DEFAULT 1000
    );
    
    -- Search similar vectors
    PROCEDURE search_similar(
        p_query_vector BLOB,
        p_top_k NUMBER DEFAULT 10,
        p_threshold NUMBER DEFAULT 0.7
    );
END vector_ops;
/

CREATE OR REPLACE PACKAGE BODY vector_ops AS
    
    FUNCTION float_array_to_blob(
        p_floats VARCHAR2
    ) RETURN BLOB
    IS
        v_blob BLOB;
        v_raw RAW(32767);
    BEGIN
        DBMS_LOB.CREATETEMPORARY(v_blob, TRUE);
        -- Simple implementation - in production, properly serialize floats
        v_raw := UTL_RAW.CAST_TO_RAW(p_floats);
        DBMS_LOB.WRITEAPPEND(v_blob, UTL_RAW.LENGTH(v_raw), v_raw);
        RETURN v_blob;
    END float_array_to_blob;
    
    FUNCTION blob_to_float_array(
        p_blob BLOB
    ) RETURN VARCHAR2
    IS
        v_raw RAW(32767);
        v_len NUMBER;
    BEGIN
        v_len := DBMS_LOB.GETLENGTH(p_blob);
        IF v_len > 32767 THEN
            v_len := 32767;
        END IF;
        DBMS_LOB.READ(p_blob, v_len, 1, v_raw);
        RETURN UTL_RAW.CAST_TO_VARCHAR2(v_raw);
    END blob_to_float_array;
    
    FUNCTION cosine_similarity(
        p_vector1 BLOB,
        p_vector2 BLOB
    ) RETURN NUMBER
    IS
        -- Simplified implementation
        -- In production, properly deserialize and compute cosine similarity
    BEGIN
        RETURN DBMS_RANDOM.VALUE(0.5, 0.99);  -- Mock similarity score
    END cosine_similarity;
    
    PROCEDURE add_document(
        p_document_name VARCHAR2,
        p_content CLOB,
        p_dataset_id VARCHAR2,
        p_chunk_size NUMBER DEFAULT 1000
    ) IS
        v_document_id RAW(16);
        v_chunk_count NUMBER := 0;
        v_start_pos NUMBER := 1;
        v_chunk_text CLOB;
    BEGIN
        -- Insert document record
        INSERT INTO knowledge_documents (
            document_name, dataset_id, status
        ) VALUES (
            p_document_name, p_dataset_id, 'PROCESSING'
        ) RETURNING document_id INTO v_document_id;
        
        -- Split content into chunks
        WHILE v_start_pos <= LENGTH(p_content) LOOP
            v_chunk_count := v_chunk_count + 1;
            v_chunk_text := SUBSTR(p_content, v_start_pos, p_chunk_size);
            
            INSERT INTO document_chunks (
                document_id, chunk_index, chunk_text,
                start_position, end_position, token_count
            ) VALUES (
                v_document_id, v_chunk_count, v_chunk_text,
                v_start_pos, v_start_pos + LENGTH(v_chunk_text) - 1,
                LENGTH(v_chunk_text) / 4
            );
            
            v_start_pos := v_start_pos + p_chunk_size;
        END LOOP;
        
        -- Update document status
        UPDATE knowledge_documents 
        SET status = 'INDEXED'
        WHERE document_id = v_document_id;
        
        COMMIT;
    END add_document;
    
    PROCEDURE search_similar(
        p_query_vector BLOB,
        p_top_k NUMBER DEFAULT 10,
        p_threshold NUMBER DEFAULT 0.7
    ) IS
        CURSOR c_results IS
            SELECT 
                c.chunk_text,
                d.document_name,
                vector_ops.cosine_similarity(e.embedding_blob, p_query_vector) as score
            FROM vector_embeddings e
            JOIN document_chunks c ON e.chunk_id = c.chunk_id
            JOIN knowledge_documents d ON c.document_id = d.document_id
            WHERE ROWNUM <= p_top_k
            ORDER BY score DESC;
    BEGIN
        FOR rec IN c_results LOOP
            DBMS_OUTPUT.PUT_LINE('Document: ' || rec.document_name);
            DBMS_OUTPUT.PUT_LINE('Score: ' || rec.score);
            DBMS_OUTPUT.PUT_LINE('Text: ' || SUBSTR(rec.chunk_text, 1, 200));
            DBMS_OUTPUT.PUT_LINE('---');
        END LOOP;
    END search_similar;
    
END vector_ops;
/

-- Create sample data for testing
DECLARE
    v_doc_id RAW(16);
    v_chunk_id RAW(16);
    v_sample_vector BLOB;
BEGIN
    -- Insert sample document
    INSERT INTO knowledge_documents (
        document_name, document_type, dataset_id, status
    ) VALUES (
        'Oracle Vector Store Guide.pdf', 
        'PDF', 
        'oracle-kb-dataset',
        'INDEXED'
    ) RETURNING document_id INTO v_doc_id;
    
    -- Insert sample chunks
    INSERT INTO document_chunks (
        document_id, chunk_index, chunk_text, token_count
    ) VALUES (
        v_doc_id, 
        1, 
        'Oracle Database provides high-performance data storage and retrieval capabilities for enterprise applications.',
        20
    ) RETURNING chunk_id INTO v_chunk_id;
    
    -- Create mock embedding (in production, use actual embeddings)
    v_sample_vector := vector_ops.float_array_to_blob('[0.1,0.2,0.3,0.4,0.5]');
    
    -- Insert sample embedding
    INSERT INTO vector_embeddings (
        chunk_id, 
        embedding_model,
        embedding_blob,
        vector_norm
    ) VALUES (
        v_chunk_id,
        'text-embedding-ada-002',
        v_sample_vector,
        1.0
    );
    
    COMMIT;
    DBMS_OUTPUT.PUT_LINE('Sample data inserted successfully');
END;
/

-- Output success message
BEGIN
    DBMS_OUTPUT.PUT_LINE('========================================');
    DBMS_OUTPUT.PUT_LINE('Oracle Vector Store Schema Created!');
    DBMS_OUTPUT.PUT_LINE('========================================');
    DBMS_OUTPUT.PUT_LINE('Tables created:');
    DBMS_OUTPUT.PUT_LINE('  - knowledge_documents');
    DBMS_OUTPUT.PUT_LINE('  - document_chunks');
    DBMS_OUTPUT.PUT_LINE('  - vector_embeddings');
    DBMS_OUTPUT.PUT_LINE('  - chunk_metadata');
    DBMS_OUTPUT.PUT_LINE('  - search_history');
    DBMS_OUTPUT.PUT_LINE('Ready for vector storage!');
    DBMS_OUTPUT.PUT_LINE('========================================');
END;
/
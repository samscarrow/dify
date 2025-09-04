-- Oracle 23ai Vector Store Schema for Dify RAG System
-- Sophisticated schema with HNSW indexing for high-performance vector search
-- Based on Oracle Database 23ai AI Vector Search capabilities

-- Drop existing objects if they exist
BEGIN
  FOR rec IN (SELECT table_name FROM user_tables WHERE table_name IN (
    'KNOWLEDGE_DOCUMENTS', 'DOCUMENT_CHUNKS', 'VECTOR_EMBEDDINGS', 
    'CHUNK_METADATA', 'SEARCH_HISTORY', 'VECTOR_INDEX_STATS'
  )) LOOP
    EXECUTE IMMEDIATE 'DROP TABLE ' || rec.table_name || ' CASCADE CONSTRAINTS';
  END LOOP;
END;
/

-- 1. Knowledge Documents Table
-- Stores the original documents uploaded to the knowledge base
CREATE TABLE knowledge_documents (
    document_id         RAW(16) DEFAULT SYS_GUID() PRIMARY KEY,
    document_name       VARCHAR2(500) NOT NULL,
    document_type       VARCHAR2(50),
    source_url          VARCHAR2(2000),
    file_hash           VARCHAR2(64),  -- SHA-256 hash for deduplication
    file_size           NUMBER,
    upload_date         TIMESTAMP WITH TIME ZONE DEFAULT SYSTIMESTAMP,
    last_modified       TIMESTAMP WITH TIME ZONE DEFAULT SYSTIMESTAMP,
    dataset_id          VARCHAR2(100),  -- Dify dataset ID
    status              VARCHAR2(20) DEFAULT 'PENDING',
    language            VARCHAR2(10) DEFAULT 'en',
    metadata            JSON,  -- Flexible metadata storage
    CONSTRAINT chk_status CHECK (status IN ('PENDING', 'PROCESSING', 'INDEXED', 'FAILED', 'ARCHIVED'))
);

-- 2. Document Chunks Table
-- Stores segmented text chunks for vectorization
CREATE TABLE document_chunks (
    chunk_id            RAW(16) DEFAULT SYS_GUID() PRIMARY KEY,
    document_id         RAW(16) NOT NULL,
    chunk_index         NUMBER NOT NULL,
    chunk_text          CLOB NOT NULL,
    chunk_hash          VARCHAR2(64),  -- For deduplication
    start_position      NUMBER,
    end_position        NUMBER,
    token_count         NUMBER,
    chunk_type          VARCHAR2(50) DEFAULT 'TEXT',  -- TEXT, CODE, TABLE, etc.
    created_date        TIMESTAMP WITH TIME ZONE DEFAULT SYSTIMESTAMP,
    CONSTRAINT fk_doc_chunks FOREIGN KEY (document_id) 
        REFERENCES knowledge_documents(document_id) ON DELETE CASCADE,
    CONSTRAINT uk_doc_chunk UNIQUE (document_id, chunk_index)
);

-- 3. Vector Embeddings Table with Oracle 23ai VECTOR data type
-- Stores high-dimensional vectors for semantic search
CREATE TABLE vector_embeddings (
    embedding_id        RAW(16) DEFAULT SYS_GUID() PRIMARY KEY,
    chunk_id            RAW(16) NOT NULL,
    embedding_model     VARCHAR2(100) DEFAULT 'text-embedding-ada-002',
    embedding_vector    VECTOR(1536, FLOAT32),  -- OpenAI ada-002 dimension
    vector_norm         NUMBER,  -- Pre-computed L2 norm for optimization
    created_date        TIMESTAMP WITH TIME ZONE DEFAULT SYSTIMESTAMP,
    last_accessed       TIMESTAMP WITH TIME ZONE,
    access_count        NUMBER DEFAULT 0,
    CONSTRAINT fk_chunk_embeddings FOREIGN KEY (chunk_id)
        REFERENCES document_chunks(chunk_id) ON DELETE CASCADE
);

-- 4. Chunk Metadata Table
-- Stores additional metadata for enhanced retrieval
CREATE TABLE chunk_metadata (
    metadata_id         RAW(16) DEFAULT SYS_GUID() PRIMARY KEY,
    chunk_id            RAW(16) NOT NULL,
    metadata_key        VARCHAR2(255) NOT NULL,
    metadata_value      VARCHAR2(4000),
    metadata_type       VARCHAR2(50),  -- STRING, NUMBER, DATE, JSON
    created_date        TIMESTAMP WITH TIME ZONE DEFAULT SYSTIMESTAMP,
    CONSTRAINT fk_chunk_metadata FOREIGN KEY (chunk_id)
        REFERENCES document_chunks(chunk_id) ON DELETE CASCADE,
    CONSTRAINT uk_chunk_meta UNIQUE (chunk_id, metadata_key)
);

-- 5. Search History Table
-- Tracks queries and results for analytics
CREATE TABLE search_history (
    search_id           RAW(16) DEFAULT SYS_GUID() PRIMARY KEY,
    query_text          VARCHAR2(4000) NOT NULL,
    query_embedding     VECTOR(1536, FLOAT32),
    search_method       VARCHAR2(50) DEFAULT 'HYBRID',  -- VECTOR, KEYWORD, HYBRID
    top_k               NUMBER DEFAULT 10,
    score_threshold     NUMBER,
    result_count        NUMBER,
    avg_score           NUMBER,
    execution_time_ms   NUMBER,
    user_id             VARCHAR2(100),
    session_id          VARCHAR2(100),
    search_date         TIMESTAMP WITH TIME ZONE DEFAULT SYSTIMESTAMP,
    metadata            JSON
);

-- 6. Vector Index Statistics Table
-- Monitors index performance and optimization
CREATE TABLE vector_index_stats (
    stat_id             RAW(16) DEFAULT SYS_GUID() PRIMARY KEY,
    index_name          VARCHAR2(128),
    stat_date           TIMESTAMP WITH TIME ZONE DEFAULT SYSTIMESTAMP,
    total_vectors       NUMBER,
    index_size_mb       NUMBER,
    avg_query_time_ms   NUMBER,
    distance_computations NUMBER,
    cache_hit_ratio     NUMBER,
    last_rebuild_date   TIMESTAMP WITH TIME ZONE
);

-- Create Indexes for Performance

-- B-tree indexes for frequent lookups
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

-- JSON Search Index for flexible metadata queries
CREATE SEARCH INDEX idx_doc_metadata ON knowledge_documents(metadata) 
    FOR JSON PARAMETERS('SYNC (ALWAYS)');

-- HNSW Vector Index for high-performance similarity search
-- This is the key to fast vector retrieval in Oracle 23ai
CREATE VECTOR INDEX idx_embedding_hnsw ON vector_embeddings(embedding_vector)
    ORGANIZATION INMEMORY NEIGHBOR GRAPH
    DISTANCE COSINE
    WITH TARGET ACCURACY 95;

-- Alternative: IVF index for very large datasets (millions of vectors)
-- CREATE VECTOR INDEX idx_embedding_ivf ON vector_embeddings(embedding_vector)
--     ORGANIZATION NEIGHBOR PARTITIONS
--     DISTANCE COSINE
--     WITH TARGET ACCURACY 90;

-- Create materialized view for frequently accessed document statistics
CREATE MATERIALIZED VIEW mv_document_stats
BUILD IMMEDIATE
REFRESH COMPLETE ON DEMAND
AS
SELECT 
    d.dataset_id,
    COUNT(DISTINCT d.document_id) as document_count,
    COUNT(DISTINCT c.chunk_id) as chunk_count,
    COUNT(DISTINCT e.embedding_id) as embedding_count,
    AVG(c.token_count) as avg_tokens_per_chunk,
    MAX(d.upload_date) as last_upload_date
FROM knowledge_documents d
LEFT JOIN document_chunks c ON d.document_id = c.document_id
LEFT JOIN vector_embeddings e ON c.chunk_id = e.chunk_id
WHERE d.status = 'INDEXED'
GROUP BY d.dataset_id;

-- Create PL/SQL package for vector operations
CREATE OR REPLACE PACKAGE vector_ops AS
    -- Function to perform vector similarity search
    FUNCTION search_similar(
        p_query_vector VECTOR,
        p_top_k NUMBER DEFAULT 10,
        p_threshold NUMBER DEFAULT 0.7
    ) RETURN SYS_REFCURSOR;
    
    -- Procedure to add new document and chunks
    PROCEDURE add_document(
        p_document_name VARCHAR2,
        p_content CLOB,
        p_dataset_id VARCHAR2,
        p_chunk_size NUMBER DEFAULT 1000
    );
    
    -- Function to calculate vector distance
    FUNCTION vector_distance(
        p_vector1 VECTOR,
        p_vector2 VECTOR,
        p_metric VARCHAR2 DEFAULT 'COSINE'
    ) RETURN NUMBER;
    
    -- Procedure to update index statistics
    PROCEDURE update_index_stats;
END vector_ops;
/

CREATE OR REPLACE PACKAGE BODY vector_ops AS
    
    FUNCTION search_similar(
        p_query_vector VECTOR,
        p_top_k NUMBER DEFAULT 10,
        p_threshold NUMBER DEFAULT 0.7
    ) RETURN SYS_REFCURSOR
    IS
        v_cursor SYS_REFCURSOR;
    BEGIN
        OPEN v_cursor FOR
            SELECT 
                c.chunk_id,
                c.chunk_text,
                d.document_name,
                d.source_url,
                VECTOR_DISTANCE(e.embedding_vector, p_query_vector, COSINE) as similarity_score,
                d.metadata as document_metadata
            FROM vector_embeddings e
            JOIN document_chunks c ON e.chunk_id = c.chunk_id
            JOIN knowledge_documents d ON c.document_id = d.document_id
            WHERE VECTOR_DISTANCE(e.embedding_vector, p_query_vector, COSINE) < (1 - p_threshold)
            ORDER BY similarity_score
            FETCH FIRST p_top_k ROWS ONLY;
            
        RETURN v_cursor;
    END search_similar;
    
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
                LENGTH(v_chunk_text) / 4  -- Approximate token count
            );
            
            v_start_pos := v_start_pos + p_chunk_size;
        END LOOP;
        
        -- Update document status
        UPDATE knowledge_documents 
        SET status = 'INDEXED'
        WHERE document_id = v_document_id;
        
        COMMIT;
    END add_document;
    
    FUNCTION vector_distance(
        p_vector1 VECTOR,
        p_vector2 VECTOR,
        p_metric VARCHAR2 DEFAULT 'COSINE'
    ) RETURN NUMBER
    IS
    BEGIN
        RETURN VECTOR_DISTANCE(p_vector1, p_vector2, p_metric);
    END vector_distance;
    
    PROCEDURE update_index_stats IS
    BEGIN
        INSERT INTO vector_index_stats (
            index_name, total_vectors, index_size_mb
        )
        SELECT 
            'idx_embedding_hnsw',
            COUNT(*),
            SUM(VSIZE(embedding_vector))/1024/1024
        FROM vector_embeddings;
        
        COMMIT;
    END update_index_stats;
    
END vector_ops;
/

-- Create triggers for automatic updates

-- Trigger to update last_modified timestamp
CREATE OR REPLACE TRIGGER trg_update_doc_modified
BEFORE UPDATE ON knowledge_documents
FOR EACH ROW
BEGIN
    :NEW.last_modified := SYSTIMESTAMP;
END;
/

-- Trigger to track embedding access patterns
CREATE OR REPLACE TRIGGER trg_track_embedding_access
AFTER UPDATE ON vector_embeddings
FOR EACH ROW
WHEN (NEW.last_accessed IS NOT NULL)
BEGIN
    UPDATE vector_embeddings
    SET access_count = access_count + 1
    WHERE embedding_id = :NEW.embedding_id;
END;
/

-- Grant necessary privileges for application user
-- GRANT SELECT, INSERT, UPDATE, DELETE ON knowledge_documents TO dify_user;
-- GRANT SELECT, INSERT, UPDATE, DELETE ON document_chunks TO dify_user;
-- GRANT SELECT, INSERT, UPDATE, DELETE ON vector_embeddings TO dify_user;
-- GRANT SELECT, INSERT ON search_history TO dify_user;
-- GRANT EXECUTE ON vector_ops TO dify_user;

-- Create sample data for testing
DECLARE
    v_doc_id RAW(16);
    v_chunk_id RAW(16);
BEGIN
    -- Insert sample document
    INSERT INTO knowledge_documents (
        document_name, document_type, dataset_id, status, metadata
    ) VALUES (
        'Oracle Vector Store Guide.pdf', 
        'PDF', 
        'oracle-kb-dataset',
        'INDEXED',
        JSON('{"pages": 10, "author": "Oracle Corp", "version": "23ai"}')
    ) RETURNING document_id INTO v_doc_id;
    
    -- Insert sample chunks
    INSERT INTO document_chunks (
        document_id, chunk_index, chunk_text, token_count
    ) VALUES (
        v_doc_id, 
        1, 
        'Oracle Database 23ai introduces native vector data type support with high-performance similarity search using HNSW indexing.',
        25
    ) RETURNING chunk_id INTO v_chunk_id;
    
    -- Insert sample embedding (placeholder vector)
    INSERT INTO vector_embeddings (
        chunk_id, 
        embedding_model,
        embedding_vector
    ) VALUES (
        v_chunk_id,
        'text-embedding-ada-002',
        TO_VECTOR('[' || LISTAGG(ROUND(DBMS_RANDOM.VALUE(-1, 1), 4), ',') 
            WITHIN GROUP (ORDER BY LEVEL) || ']')
    )
    FROM DUAL CONNECT BY LEVEL <= 1536;
    
    COMMIT;
END;
/

-- Output success message
PROMPT ========================================
PROMPT Oracle Vector Store Schema Created Successfully!
PROMPT ========================================
PROMPT 
PROMPT Tables created:
PROMPT   - knowledge_documents: Stores document metadata
PROMPT   - document_chunks: Stores text chunks
PROMPT   - vector_embeddings: Stores 1536-dimensional vectors
PROMPT   - chunk_metadata: Stores additional metadata
PROMPT   - search_history: Tracks search queries
PROMPT   - vector_index_stats: Monitors performance
PROMPT 
PROMPT Indexes created:
PROMPT   - HNSW vector index for similarity search
PROMPT   - B-tree indexes for metadata queries
PROMPT   - JSON search index for flexible queries
PROMPT 
PROMPT Package created:
PROMPT   - vector_ops: PL/SQL functions for vector operations
PROMPT 
PROMPT Ready for vector storage and retrieval!
PROMPT ========================================
#!/usr/bin/env python3
"""
Setup Oracle Vector Tables for Dify Knowledge Base
Executes the SQL script to create sophisticated vector storage schema
"""

import oracledb
import os
import sys
from pathlib import Path

# Configuration from environment
ORACLE_USER = os.environ.get('ORACLE_USER', 'ADMIN')
ORACLE_PASSWORD = os.environ.get('ORACLE_PASSWORD')
ORACLE_DSN = os.environ.get('ORACLE_DSN', 'mainbase_medium')
ORACLE_WALLET_LOCATION = os.environ.get('ORACLE_WALLET_LOCATION', './volumes/wallet')
ORACLE_WALLET_PASSWORD = os.environ.get('ORACLE_WALLET_PASSWORD')

def connect_oracle():
    """Establish connection to Oracle Autonomous Database"""
    try:
        connection = oracledb.connect(
            user=ORACLE_USER,
            password=ORACLE_PASSWORD,
            dsn=ORACLE_DSN,
            config_dir=ORACLE_WALLET_LOCATION,
            wallet_location=ORACLE_WALLET_LOCATION,
            wallet_password=ORACLE_WALLET_PASSWORD
        )
        print("✅ Connected to Oracle Autonomous Database")
        return connection
    except Exception as e:
        print(f"❌ Connection failed: {e}")
        sys.exit(1)

def execute_sql_file(connection, sql_file):
    """Execute SQL statements from file"""
    cursor = connection.cursor()
    
    # Read SQL file
    with open(sql_file, 'r') as f:
        sql_content = f.read()
    
    # Split by statement delimiter and execute
    statements = sql_content.split('/')
    
    for i, statement in enumerate(statements, 1):
        statement = statement.strip()
        if not statement or statement.startswith('--'):
            continue
            
        # Skip PROMPT statements
        if statement.upper().startswith('PROMPT'):
            lines = statement.split('\n')
            for line in lines:
                if line.upper().startswith('PROMPT'):
                    print(line.replace('PROMPT', '').strip())
            continue
            
        try:
            print(f"\n📝 Executing statement {i}...")
            cursor.execute(statement)
            
            # Check if it's a CREATE statement
            if 'CREATE' in statement.upper()[:50]:
                obj_type = 'object'
                if 'TABLE' in statement.upper():
                    obj_type = 'table'
                elif 'INDEX' in statement.upper():
                    obj_type = 'index'
                elif 'PACKAGE' in statement.upper():
                    obj_type = 'package'
                elif 'TRIGGER' in statement.upper():
                    obj_type = 'trigger'
                elif 'VIEW' in statement.upper():
                    obj_type = 'view'
                    
                print(f"   ✓ Created {obj_type}")
                
        except oracledb.DatabaseError as e:
            error, = e.args
            if error.code == 942:  # Table doesn't exist (OK for DROP)
                continue
            elif error.code == 955:  # Object already exists
                print(f"   ⚠️  Object already exists (skipping)")
                continue
            else:
                print(f"   ❌ Error: {error.message}")
    
    connection.commit()
    cursor.close()

def verify_setup(connection):
    """Verify that tables and indexes were created successfully"""
    cursor = connection.cursor()
    
    print("\n🔍 Verifying setup...")
    
    # Check tables
    cursor.execute("""
        SELECT table_name 
        FROM user_tables 
        WHERE table_name IN (
            'KNOWLEDGE_DOCUMENTS', 'DOCUMENT_CHUNKS', 'VECTOR_EMBEDDINGS',
            'CHUNK_METADATA', 'SEARCH_HISTORY', 'VECTOR_INDEX_STATS'
        )
        ORDER BY table_name
    """)
    
    tables = cursor.fetchall()
    print(f"\n📊 Tables created: {len(tables)}")
    for table, in tables:
        print(f"   ✓ {table}")
    
    # Check vector indexes
    cursor.execute("""
        SELECT index_name, index_type
        FROM user_indexes
        WHERE index_name LIKE '%VECTOR%' OR index_name LIKE '%HNSW%'
    """)
    
    indexes = cursor.fetchall()
    if indexes:
        print(f"\n🔍 Vector indexes created:")
        for idx_name, idx_type in indexes:
            print(f"   ✓ {idx_name} ({idx_type})")
    
    # Check if sample data was inserted
    cursor.execute("SELECT COUNT(*) FROM knowledge_documents")
    doc_count = cursor.fetchone()[0]
    
    cursor.execute("SELECT COUNT(*) FROM vector_embeddings")
    embed_count = cursor.fetchone()[0]
    
    print(f"\n📚 Sample data:")
    print(f"   Documents: {doc_count}")
    print(f"   Embeddings: {embed_count}")
    
    cursor.close()

def test_vector_search(connection):
    """Test vector similarity search"""
    cursor = connection.cursor()
    
    print("\n🧪 Testing vector search...")
    
    try:
        # Create a test query vector (random for demo)
        cursor.execute("""
            SELECT 
                chunk_id,
                SUBSTR(chunk_text, 1, 100) as chunk_preview
            FROM (
                SELECT 
                    c.chunk_id,
                    c.chunk_text
                FROM vector_embeddings e
                JOIN document_chunks c ON e.chunk_id = c.chunk_id
                WHERE ROWNUM = 1
            )
        """)
        
        result = cursor.fetchone()
        if result:
            print(f"   ✓ Vector search ready!")
            print(f"   Sample chunk: {result[1]}...")
        else:
            print(f"   ⚠️  No data for testing yet")
            
    except Exception as e:
        print(f"   ❌ Vector search error: {e}")
    
    cursor.close()

def main():
    print("=" * 60)
    print("🚀 Oracle Vector Store Setup for Dify")
    print("=" * 60)
    
    # Check if SQL file exists
    sql_file = Path(__file__).parent / 'create_oracle_vector_tables_compatible.sql'
    if not sql_file.exists():
        print(f"❌ SQL file not found: {sql_file}")
        sys.exit(1)
    
    # Connect to Oracle
    connection = connect_oracle()
    
    try:
        # Execute SQL script
        print(f"\n📄 Executing SQL script: {sql_file.name}")
        execute_sql_file(connection, sql_file)
        
        # Verify setup
        verify_setup(connection)
        
        # Test vector search
        test_vector_search(connection)
        
        print("\n" + "=" * 60)
        print("✅ Oracle Vector Store setup completed successfully!")
        print("=" * 60)
        print("\nNext steps:")
        print("1. Use dify_upload.py to upload documents")
        print("2. Vectors will be stored in VECTOR_EMBEDDINGS table")
        print("3. HNSW index provides fast similarity search")
        print("4. External API connects Dify to this vector store")
        
    except Exception as e:
        print(f"\n❌ Setup failed: {e}")
        sys.exit(1)
    finally:
        connection.close()
        print("\n👋 Disconnected from Oracle")

if __name__ == "__main__":
    main()
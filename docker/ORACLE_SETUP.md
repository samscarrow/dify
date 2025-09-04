# Oracle Database Setup for Dify

## Configuration Summary

### 1. Oracle Autonomous Database Details
- **Host**: adb.us-chicago-1.oraclecloud.com
- **Port**: 1522
- **Service Name**: gfca71b2aacce62_mainbase_medium.adb.oraclecloud.com
- **TNS Alias**: mainbase_medium
- **Wallet Location**: ./volumes/wallet/

### 2. Required Configuration Changes

#### Update .env file with your credentials:
```bash
# Database credentials (lines 217-219)
DB_USERNAME=ADMIN
DB_PASSWORD=YourOraclePasswordHere  # CHANGE THIS!

# Oracle Vector Store credentials (lines 572-578)
ORACLE_USER=ADMIN
ORACLE_PASSWORD=YourOraclePasswordHere  # CHANGE THIS!
ORACLE_WALLET_PASSWORD=YourWalletPasswordHere  # CHANGE THIS!
```

### 3. Files Modified
- `.env`: Changed from PostgreSQL to Oracle configuration
- `docker-compose.yaml`: Added wallet mount to api and worker services
- `middleware.env`: Disabled PostgreSQL configuration
- Wallet files copied to `./volumes/wallet/`

### 4. Vector Store Configuration
- Changed from `weaviate` to `oracle` for vector storage
- Oracle will handle both regular database and vector operations

### 5. Important Notes
- PostgreSQL container is disabled but configuration remains for potential rollback
- Oracle Autonomous Database is set to `true` in configuration
- Wallet files are mounted at `/app/api/storage/wallet` in containers

### 6. To Start Services
1. First, update the passwords in `.env` file
2. Stop existing containers: `docker compose down`
3. Start with Oracle backend: `docker compose up -d`

### 7. Connection Test
After starting, verify Oracle connection:
```bash
docker compose logs api | grep -i oracle
```

### 8. Rollback Instructions
To revert to PostgreSQL:
1. Edit `.env`:
   - Uncomment PostgreSQL settings (lines 211-215)
   - Comment Oracle settings
   - Change `VECTOR_STORE=oracle` back to `VECTOR_STORE=weaviate`
2. Edit `middleware.env`: Uncomment PostgreSQL settings
3. Restart services
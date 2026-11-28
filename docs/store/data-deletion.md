# Data Deletion — Illam

Illam does **not** store any copy of your household data, backups, or account information on any developer server. All data resides on your family’s phones and in any personal backup or relay destination you chose.

## How to Delete Your Data

1. **Wipe data from this phone:**
   Open the app → tap **Profile** → choose **Remove from this phone**. This erases your local encrypted database, local OAuth credentials/drafts, and encryption keys from the device.
2. **Leave a shared home:**
   Open **Profile → Home & members** to leave the household.
3. **Delete a home (admins):**
   Admins can delete the home from **Home & members** so synced member devices remove the household.
4. **Delete your encrypted backups:**
   Open the storage destination you configured (your Nextcloud/WebDAV, S3 bucket, SFTP server, local/USB folder, or cloud app folder) and delete the `.nmbak` backup files.
5. **Delete experimental Remote Sync / Gmail data (if used):**
   Delete your Cloud Firestore database in your own Firebase Console, or revoke your own Desktop OAuth client access in your Google Account security settings.

## Contact

For questions about data deletion, contact: pvkarthikk@gmail.com

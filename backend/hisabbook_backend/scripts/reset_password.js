/**
 * npm run reset-password -- <mobile>
 *
 * For when a user forgot the password. Run on your laptop (uses MONGODB_URI in .env — check it
 * is the live database). Before running: make sure the call came from the account's own mobile.
 * Shows the account and asks you to type YES. Then prints a temporary password once: read it out
 * on the phone (do not send it in writing). The user logs in with it and sets a new one in
 * Account → Change password. Every phone of that account is logged out.
 */
require('dotenv').config({ quiet: true });
const readline = require('readline/promises');
const mongoose = require('mongoose');
const User = require('../src/modules/users/user.model');
const { resetPassword, findAccount, LOG_FILE } = require('./reset_password_lib');

async function main() {
  const mobile = process.argv[2];
  if (!mobile) throw new Error('Usage: npm run reset-password -- <mobile>');
  if (!process.env.MONGODB_URI) throw new Error('MONGODB_URI is not set (backend .env)');

  await mongoose.connect(process.env.MONGODB_URI, { serverSelectionTimeoutMS: 20000 });
  try {
    const user = await findAccount(User, mobile);
    console.log(`Database: ${mongoose.connection.db.databaseName}`);
    console.log(`Account:  ${user.name}${user.businessName ? ` · ${user.businessName}` : ''} (${user.mobile})`);
    const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
    const answer = await rl.question('Reset this password and log out every phone? Type YES: ');
    rl.close();
    if (answer.trim() !== 'YES') {
      console.log('Nothing changed.');
      return;
    }
    const { password } = await resetPassword(User, mobile);
    console.log('');
    console.log(`Temporary password: ${password}`);
    console.log('Read it out on the phone. They log in with it, then Account → Change password.');
    console.log(`Logged in ${LOG_FILE} (without the password).`);
  } finally {
    await mongoose.disconnect();
  }
}

main().catch((err) => {
  console.error(`RESET FAILED: ${err.message}`);
  process.exit(1);
});

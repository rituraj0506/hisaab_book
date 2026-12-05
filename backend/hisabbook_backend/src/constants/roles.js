// Only lenders (owners) have accounts; borrowers never log in.
const ROLES = Object.freeze({
  OWNER: 'owner',
});

const USER_STATUS = Object.freeze({
  ACTIVE: 'active',
  DISABLED: 'disabled',
});

module.exports = { ROLES, USER_STATUS };

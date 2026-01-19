# Island AidHub - Local Backend (Optional)

This is a tiny Node/Express scaffold you can run locally as an alternative to Firestore during development.

Files:

- `server.js` - small Express server with endpoints for `/applications` and `/feedbacks`.
- `db.json` - simple JSON file used as data persistence.

Quick start (PowerShell):

```powershell
cd backend
npm install
````markdown
# Island AidHub - Local Backend (Disabled)

The local Node/Express backend that used to live here has been disabled to
avoid accidental usage while the application is tested on real devices.

Files remain as placeholders but the server has been turned into a no-op
script. If you need the backend restored later, revert this folder from
version control or contact the project maintainer.

````
- `POST /feedbacks` - add feedback (JSON body)

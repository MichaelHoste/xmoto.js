// A simple static file server for development use.
var express = require('express');
var app = express();
var port = process.env.PORT || 3001;
app.use('/', express.static(__dirname));
app.listen(port);
console.log("Server listening on http://localhost:" + port);

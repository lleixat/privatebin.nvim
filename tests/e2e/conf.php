;<?php http_response_code(403); /*
; Minimal PrivateBin server config for the e2e suite: no rate limit between posts.
[main]

[traffic]
limit = 0

[model]
class = Filesystem

[model_options]
dir = PATH "data"

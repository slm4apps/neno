# in-sandbox client: wait for the server on loopback, request /, print the reply
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
  curl -s -m 2 -o /tmp/out -w 'HTTP %{http_code}\n' "http://127.0.0.1:$NENO_PORT/" && break
  sleep 0.5
done
cat /tmp/out
grep -q "hello from neno" /tmp/out

const DEPLOY_URL = "http://discussion-board-load-balancer-1905719303.us-east-1.elb.amazonaws.com";

const API_BASE =
  location.hostname === "127.0.0.1" || location.hostname === "localhost"
    ? "http://127.0.0.1:5001"
    : DEPLOY_URL;

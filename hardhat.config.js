require("@nomicfoundation/hardhat-ethers");
require("@nomicfoundation/hardhat-chai-matchers");

/**
 * Hardhat config for AgentTips.
 *
 * Networks:
 *  - hardhat (default): in-process test chain, no keys needed.
 *  - bsc: BNB Smart Chain mainnet (chainId 56). The deployer key is read
 *    from the PRIVATE_KEY environment variable ONLY (never commit a key;
 *    .env is gitignored). RPC can be overridden with BSC_RPC_URL.
 */
const PRIVATE_KEY = process.env.PRIVATE_KEY || "";
const BSC_RPC_URL = process.env.BSC_RPC_URL || "https://bsc-dataseed.binance.org";

/** @type import('hardhat/config').HardhatUserConfig */
module.exports = {
  solidity: {
    version: "0.8.24",
    settings: {
      optimizer: { enabled: true, runs: 200 },
    },
  },
  networks: {
    bsc: {
      url: BSC_RPC_URL,
      chainId: 56,
      accounts: PRIVATE_KEY ? [PRIVATE_KEY] : [],
    },
  },
};

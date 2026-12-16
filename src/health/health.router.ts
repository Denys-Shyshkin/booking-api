import { type Request, type Response, Router } from "express";

export const healthRouter = Router();

healthRouter.get("/", getHealthHandler);

function getHealthHandler(req: Request, res: Response): void {
  res.json({
    status: "ok",
    uptime: Math.round(process.uptime()),
  });
}
